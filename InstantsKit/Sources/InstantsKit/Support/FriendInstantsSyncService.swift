import Foundation
import Supabase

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

    private init() {}

    /// Fetches every accepted friend (even ones with no visible photo —
    /// the widget's group picker needs to list them regardless),
    /// downloads whichever ones have a current instant *visible to the
    /// signed-in user* (RLS — see migration `00006` — now does this
    /// filtering, not an explicit friend-ID list), caches the images,
    /// and writes the combined result plus the user's groups to the App
    /// Group store. Returns what it wrote, for callers that want to
    /// show sync state in the UI.
    @discardableResult
    public func sync() async throws -> [FriendInstant] {
        guard let me = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }

        let friendships = try await FriendshipRepository.shared.fetchFriends()
        let friends = friendships.map { $0.otherProfile(currentUserID: me) }

        // RLS on `instants` (migration 00006) already limits this to
        // rows shared to a group the signed-in user is a member of, or
        // their own — no explicit friend-ID filter needed here anymore.
        let instants: [Instant] = try await client
            .from("instants")
            .select()
            .order("created_at", ascending: false)
            .execute()
            .value
        var instantsByUserID: [UUID: Instant] = [:]
        for instant in instants where instantsByUserID[instant.userID] == nil {
            instantsByUserID[instant.userID] = instant
        }

        var results: [FriendInstant] = []
        for friend in friends {
            guard let instant = instantsByUserID[friend.id] else {
                // No visible photo — still include them so widget
                // configuration can offer them as part of a group.
                results.append(FriendInstant(friend: friend, instant: nil, cachedImageFileName: nil))
                continue
            }
            let fileName = try? await downloadAndCache(instant)
            results.append(FriendInstant(friend: friend, instant: instant, cachedImageFileName: fileName))
        }

        AppGroupStore.saveFriendInstants(results)
        try? await syncGroups()
        return results
    }

    private func syncGroups() async throws {
        let groups = try await GroupRepository.shared.fetchMyGroupsWithMembers()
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

    private func downloadAndCache(_ instant: Instant) async throws -> String {
        let signedURL = try await client.storage
            .from(Self.bucket)
            .createSignedURL(path: instant.storagePath, expiresIn: Self.signedURLExpirySeconds)
        let (data, _) = try await URLSession.shared.data(from: signedURL)
        return try ImageCache.store(data, forInstantID: instant.id)
    }
}
