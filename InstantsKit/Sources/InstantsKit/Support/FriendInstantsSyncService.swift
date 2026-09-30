import Foundation
import Supabase
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Pulls the signed-in user's friends + their visible instants from
/// Supabase, downloads each photo, and writes the result into the App
/// Group cache the widget reads from (see `AppGroupStore`, `ImageCache`).
/// Also syncs the user's groups, so the widget's group picker and
/// tap-to-cycle stacking have something to work from — see
/// `GroupEntityQuery`/`InstantTimelineProvider` in the widget target.
///
/// Deliberately lives in InstantsKit (not the app target) even though
/// only the app calls it today, because the widget extension is a
/// plausible future caller too — see CLAUDE.md's note on iOS 18 per-
/// widget push tokens as a documented future optimization.
public final class FriendInstantsSyncService: Sendable {
    public static let shared = FriendInstantsSyncService()

    private var client: SupabaseClient { SupabaseService.shared.client }
    private static let bucket = "instant-photos"
    /// Signed URLs are single-use-download-window, not stored — short
    /// expiry is fine since we download immediately and cache locally.
    private static let signedURLExpirySeconds = 60
    /// How long a friend's newest instant still counts as their
    /// "current" one for friend/widget visibility — confirmed with the
    /// user this is visibility-only, not deletion: the row and its
    /// Storage object stay forever (Profile's own History list is
    /// unaffected), a friend whose newest post is older than this just
    /// renders as "no instant yet" instead of a stale photo.
    ///
    /// Deliberately 2h, not 24h (was 24h through 2026-09-24) — a later
    /// product decision to lean closer to Snapchat/Locket's "moment"
    /// feel: a friend's photo should stop being the widget's "current"
    /// one well before a day has passed. This is intentionally decoupled
    /// from `group_streaks`' 24h calendar-day completion window (see
    /// `GroupRepository`/migration `00012`) — an instant can drop out of
    /// visibility here while still counting toward that day's streak.
    ///
    /// Public so the UI can show a real countdown (e.g. `CalendarView`'s
    /// "friends can see this for Xh Ym more" badge on the current
    /// instant) instead of a second hardcoded `2 * 60 * 60` — one source
    /// of truth for what "current" means.
    public static let visibilityWindow: TimeInterval = 2 * 60 * 60

    private init() {}

    /// See `SyncCoalescer` — overlapping callers share one run instead of
    /// each firing their own full round of network requests.
    private let coalescer = SyncCoalescer<[FriendInstant]>()

    /// Fetches every accepted friend (even ones with no visible photo —
    /// the widget's group picker needs to list them regardless),
    /// downloads whichever ones have a current instant *visible to the
    /// signed-in user* (RLS — see migration `00006` — now does this
    /// filtering, not an explicit friend-ID list), caches the images,
    /// and writes the combined result plus the user's groups to the App
    /// Group store. Returns what it wrote, for callers that want to
    /// show sync state in the UI.
    ///
    /// Also asks WidgetKit to redraw once the cache is written — every
    /// caller used to have to remember that, and most in-app ones
    /// (Social refresh, Capture's chip, …) didn't, so the widget kept
    /// showing the old cache for up to 30 minutes.
    @discardableResult
    public func sync() async throws -> [FriendInstant] {
        try await coalescer.run { [self] in
            let results = try await performSync()
            #if canImport(WidgetKit)
            WidgetCenter.shared.reloadAllTimelines()
            #endif
            return results
        }
    }

    /// Fire-and-forget sync, for after a local change that affects what
    /// the widget/feed should show (accepting or removing a friend,
    /// blocking, editing a group) — those used to leave the widget stale
    /// until some unrelated sync happened to run.
    public func syncInBackground() {
        Task { _ = try? await sync() }
    }

    private func performSync() async throws -> [FriendInstant] {
        guard let me = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }

        let now = Date()
        let cutoff = now.addingTimeInterval(-Self.visibilityWindow)
        // Only rows that can matter: friends' instants inside the
        // visibility window, plus the caller's own posts since UTC
        // midnight (for the streak reminder below). Was an unfiltered
        // select of every visible instant ever — history is never
        // deleted, so that grew without bound on every sync.
        let fetchSince = min(cutoff, Self.startOfUTCDay(now))

        // Independent requests run concurrently — this used to be a
        // strict chain (views → friends → instants → downloads → groups).
        // Widget taps are recorded offline in the App Group; upload them.
        async let flushedViews: Void = InstantViewRepository.shared.flushPending()
        async let fetchedFriends = FriendshipRepository.shared.fetchFriendProfiles()
        async let fetchedGroups = try? GroupRepository.shared.fetchMyGroupsWithMembers()
        // RLS on `instants` (migration 00006) already limits this to
        // rows shared to a group the signed-in user is a member of, or
        // their own — no explicit friend-ID filter needed here anymore.
        async let fetchedInstants: [Instant] = client
            .from("instants")
            .select()
            .gte("created_at", value: ISO8601DateFormatter().string(from: fetchSince))
            .order("created_at", ascending: false)
            .execute()
            .value

        let friends = try await fetchedFriends
        let instants = try await fetchedInstants

        var mutableInstantsByUserID: [UUID: Instant] = [:]
        for instant in instants where instant.createdAt >= cutoff && mutableInstantsByUserID[instant.userID] == nil {
            mutableInstantsByUserID[instant.userID] = instant
        }
        // Immutable from here on — the task group below captures this
        // across concurrent child tasks, which requires a `let`.
        let instantsByUserID = mutableInstantsByUserID

        // Captured before overwriting, so a just-changed instant (a new
        // post since the last sync) can be told apart from "same photo,
        // synced again" below — see the stack-index reset this drives.
        let previousInstantIDByFriendID: [UUID: UUID] = Dictionary(
            // Only photos that actually made it into the cache count as
            // "already seen by the widget" — if a download failed last
            // time, the retry that succeeds should still feature it.
            AppGroupStore.loadFriendInstants().compactMap { previous in
                guard previous.cachedImageFileName != nil else { return nil }
                return previous.instant.map { (previous.friend.id, $0.id) }
            },
            uniquingKeysWith: { first, _ in first }
        )

        // Downloads run concurrently (a `TaskGroup`), not one friend at a
        // time — with N friends this used to be N sequential round trips
        // (network request + download) before the sync finished, which
        // is exactly the kind of "the app feels slow to load" delay real
        // usage surfaced. A cache hit inside `downloadAndCache` still
        // short-circuits immediately either way.
        let results: [FriendInstant] = await withTaskGroup(of: FriendInstant.self) { taskGroup in
            for friend in friends {
                taskGroup.addTask {
                    guard let instant = instantsByUserID[friend.id] else {
                        // No visible photo — still include them so widget
                        // configuration can offer them as part of a group.
                        return FriendInstant(friend: friend, instant: nil, cachedImageFileName: nil)
                    }
                    let fileName = try? await self.downloadAndCache(instant)
                    return FriendInstant(friend: friend, instant: instant, cachedImageFileName: fileName)
                }
            }
            var byFriendID: [UUID: FriendInstant] = [:]
            for await item in taskGroup {
                byFriendID[item.friend.id] = item
            }
            // Order is cosmetic here (only `WidgetStack.members(of:)`'s
            // group-member order actually matters for display), but kept
            // stable/matching `friends` rather than task-completion order.
            return friends.map { byFriendID[$0.id] ?? FriendInstant(friend: $0, instant: nil, cachedImageFileName: nil) }
        }

        // Friends whose *cached* instant id just changed — a genuinely
        // new post since the last time this ran, not merely "still the
        // same photo, synced again" (which must NOT reset anyone's
        // browsing position on the widget).
        let friendIDsWithNewPost = Set(results.compactMap { item -> UUID? in
            guard let instant = item.instant, item.cachedImageFileName != nil else { return nil }
            return previousInstantIDByFriendID[item.friend.id] != instant.id ? item.friend.id : nil
        })

        AppGroupStore.saveFriendInstants(results)

        // Same write order as before (friend instants, then groups, then
        // the stack reset that reads both) — only the *fetch* moved up.
        if let groups = await fetchedGroups {
            saveGroups(groups)
            // A friend's new post should always surface as the widget's
            // front-facing photo, not require tapping through a stale
            // cycle position to reach it — see CLAUDE.md's 2026-09-29
            // "most recent instant isn't shown first" changelog entry.
            // Must run after saveFriendInstants/saveGroups above, since
            // WidgetStack.members(of:) reads both from the App Group
            // cache this just wrote.
            featureNewPosts(friendIDsWithNewPost: friendIDsWithNewPost, groups: groups)

            // Piggybacks on this sync's already-fetched `instants` (RLS
            // includes the caller's own rows) rather than a separate
            // query — see StreakReminderScheduler's doc comment on why
            // this lives here (called from several screens) instead of
            // only the Calendar tab.
            await StreakReminderScheduler.requestAuthorizationIfNeeded()
            await StreakReminderScheduler.reschedule(
                groups: groups,
                postedToday: hasPostedTodayUTC(instants, userID: me)
            )
        }
        await flushedViews
        return results
    }

    private static func startOfUTCDay(_ date: Date) -> Date {
        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return utcCalendar.startOfDay(for: date)
    }

    /// For every group containing at least one friend who just posted a
    /// new instant, features whichever of those friends posted most
    /// recently on that group's widget — the "always show the newest"
    /// rule. Groups with no newly-posted member are left untouched, so a
    /// user mid-browse on an unrelated group isn't reset by an unrelated
    /// sync. Stored by friend id (see `AppGroupStore.featuredFriendID`).
    private func featureNewPosts(friendIDsWithNewPost: Set<UUID>, groups: [GroupWithMembers]) {
        guard !friendIDsWithNewPost.isEmpty else { return }
        let instantByFriendID = Dictionary(
            AppGroupStore.loadFriendInstants().map { ($0.friend.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        for group in groups {
            let newlyPosted = group.members.map(\.id).filter { friendIDsWithNewPost.contains($0) }
            // If several members in this group posted since the last
            // sync, feature whoever's post is the most recent of them.
            let featured = newlyPosted.max { lhs, rhs in
                let lhsDate = instantByFriendID[lhs]?.instant?.createdAt ?? .distantPast
                let rhsDate = instantByFriendID[rhs]?.instant?.createdAt ?? .distantPast
                return lhsDate < rhsDate
            }
            guard let featured else { continue }
            AppGroupStore.setFeaturedFriendID(featured, forGroupID: group.id)
        }
    }

    private func saveGroups(_ groups: [GroupWithMembers]) {
        let widgetGroups = groups.map { g in
            WidgetGroup(
                id: g.group.id,
                name: g.group.name,
                isDefault: g.group.isDefault,
                memberIDs: g.members.map(\.id)
            )
        }
        AppGroupStore.saveGroups(widgetGroups)
    }

    private func hasPostedTodayUTC(_ instants: [Instant], userID: UUID) -> Bool {
        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return instants.contains { $0.userID == userID && utcCalendar.isDateInToday($0.createdAt) }
    }

    private func downloadAndCache(_ instant: Instant) async throws -> String {
        // The cache file name is keyed by instant id (see `ImageCache.
        // store`), which only changes when a friend posts a genuinely
        // new instant — so a cache hit is a correct "nothing changed"
        // signal, not a staleness risk. Without this check, every sync
        // (manual "Sync Now", app launch, the widget's periodic 30-
        // minute reload) re-downloaded every friend's current photo
        // even when unchanged, burning Supabase's free-tier egress
        // budget for no reason.
        let fileName = ImageCache.fileName(forInstantID: instant.id)
        if ImageCache.isValidImage(fileName: fileName) {
            return fileName
        }
        let signedURL = try await client.storage
            .from(Self.bucket)
            .createSignedURL(path: instant.storagePath, expiresIn: Self.signedURLExpirySeconds)
        let (data, response) = try await URLSession.shared.data(from: signedURL)
        // Never cache an error body (expired URL, 4xx/5xx) as the photo —
        // the file name is the instant id, so a bad file used to stick as
        // a blank widget tile until the friend posted again.
        guard (response as? HTTPURLResponse)?.statusCode == 200, ImageCache.isImageData(data) else {
            throw URLError(.cannotDecodeContentData)
        }
        return try ImageCache.store(data, forInstantID: instant.id)
    }
}
