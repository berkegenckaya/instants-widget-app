import Foundation
import InstantsKit
import Observation

/// Backs the Calendar tab — the signed-in user's own instant history as
/// a monthly grid, plus group streaks. Formerly `ProfileViewModel`'s
/// Calendar segment when Profile still owned this content directly; see
/// the 2026-09-27 changelog entry on why Calendar became its own tab
/// instead of something reached via the corner profile button.
@MainActor
@Observable
final class CalendarViewModel {
    private(set) var profile: Profile?
    private(set) var instants: [Instant] = [] {
        didSet { instantsByDay = Self.groupByDay(instants) }
    }
    /// Own instants grouped by local calendar day, for the monthly
    /// grid — deliberately the device's calendar/timezone rather than
    /// the UTC day the streak cron evaluates on. Stored (recomputed only
    /// when `instants` changes); it used to be a computed property that
    /// regrouped the whole history once per day cell, 42 times a render.
    private(set) var instantsByDay: [Date: [Instant]] = [:]
    private var lastLoadedAt: Date?
    /// How long a tab re-appearance may reuse the last load.
    private static let reloadThrottle: TimeInterval = 60
    private(set) var signedURLs: [UUID: URL] = [:]
    /// Seen-by count and reaction tallies per own instant.
    private(set) var viewCounts: [UUID: Int] = [:]
    private(set) var reactionSummaries: [UUID: [String: Int]] = [:]
    /// Streaks for every group the user belongs to — see `GroupStreak`'s
    /// doc comment. Powers the Calendar segment's 🔥 badges.
    private(set) var groupStreaks: [GroupWithMembers] = []
    /// Bumped whenever a reload finds any group's streak higher than it
    /// was on the *previous* load this session — a haptic/animation
    /// trigger for `CalendarView`'s streak row, not a data value itself.
    /// Guarded against firing on the very first load (see `load()`),
    /// where every already-existing streak would otherwise look like a
    /// fresh increase.
    private(set) var streakIncreaseTrigger = 0
    private var hasLoadedOnce = false
    var isLoading = false
    var errorMessage: String?

    /// Current instant is just the newest of `instants` — same "latest
    /// wins" rule the widget uses, see FriendInstantsSyncService.
    var current: Instant? { instants.first }
    var history: [Instant] { Array(instants.dropFirst()) }

    private static func groupByDay(_ instants: [Instant]) -> [Date: [Instant]] {
        let calendar = Calendar.current
        return Dictionary(grouping: instants) { calendar.startOfDay(for: $0.createdAt) }
    }

    /// For tab re-appearance: skips the reload if the last successful one
    /// was under a minute ago. Posting (`InstantsChangeSignal`) and
    /// pull-to-refresh call `load()` directly and are never throttled.
    func loadIfStale() async {
        if let lastLoadedAt, Date().timeIntervalSince(lastLoadedAt) < Self.reloadThrottle { return }
        await load()
    }

    func load() async {
        errorMessage = nil
        isLoading = true
        defer { isLoading = false }
        do {
            async let fetchedProfile = ProfileRepository.shared.fetchOwnProfile()
            async let fetchedInstants = InstantRepository.shared.fetchMyInstants()
            async let fetchedGroups = GroupRepository.shared.fetchMyGroupsWithMembers()
            let (profileResult, instantsResult, groupsResult) = try await (fetchedProfile, fetchedInstants, fetchedGroups)
            profile = profileResult
            instants = instantsResult

            let previousStreaks = Dictionary(uniqueKeysWithValues: groupStreaks.map { ($0.group.id, $0.streak.currentStreak) })
            let anyIncreased = groupsResult.contains { (previousStreaks[$0.group.id] ?? 0) < $0.streak.currentStreak }
            groupStreaks = groupsResult
            if hasLoadedOnce, anyIncreased {
                streakIncreaseTrigger += 1
            }
            hasLoadedOnce = true

            // Both in parallel, and in id chunks: every row of the
            // Activity history shows these, but a single `in (...)`
            // filter over the whole (never-deleted) history made the
            // request URL grow without bound.
            let ids = instantsResult.map(\.id)
            async let counts = Self.chunked(ids) { try await InstantViewRepository.shared.viewCounts(for: $0) }
            async let summaries = Self.chunked(ids) { try await ReactionRepository.shared.summaries(for: $0) }
            viewCounts = await counts
            reactionSummaries = await summaries
            lastLoadedAt = Date()
            // Streak-reminder scheduling itself now happens inside
            // `FriendInstantsSyncService.sync()` — called from Capture/
            // Social/Widget setup far more often than this tab is
            // visited, so it lives there instead of duplicated here. See
            // that type's doc comment.
        } catch is CancellationError {
            // See FriendsFeedViewModel.load() — expected when a
            // pull-to-refresh or InstantsChangeSignal-triggered reload is
            // superseded, not a real error.
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func delete(_ instant: Instant) async {
        do {
            try await InstantRepository.shared.deleteInstant(instant)
            instants.removeAll { $0.id == instant.id }
            OwnPhotoCache.remove(instant.id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Runs `fetch` over `ids` in chunks of 100, concurrently, merging
    /// the dictionaries. A failed chunk is skipped (same best-effort
    /// behavior as the old single `try?` call).
    private static func chunked<Value: Sendable>(
        _ ids: [UUID],
        fetch: @escaping @Sendable ([UUID]) async throws -> [UUID: Value]
    ) async -> [UUID: Value] {
        let chunks = stride(from: 0, to: ids.count, by: 100).map { Array(ids[$0..<min($0 + 100, ids.count)]) }
        return await withTaskGroup(of: [UUID: Value].self) { group in
            for chunk in chunks {
                group.addTask { (try? await fetch(chunk)) ?? [:] }
            }
            var merged: [UUID: Value] = [:]
            for await part in group {
                merged.merge(part) { first, _ in first }
            }
            return merged
        }
    }

    /// Signed URLs are fetched lazily per row/day cell and cached for
    /// this screen's lifetime — cheap for a handful of instants, avoids
    /// a burst of Storage calls for someone with a long history.
    func signedURL(for instant: Instant) async -> URL? {
        if let cached = signedURLs[instant.id] { return cached }
        guard let url = try? await InstantRepository.shared.signedURL(for: instant) else { return nil }
        signedURLs[instant.id] = url
        return url
    }
}
