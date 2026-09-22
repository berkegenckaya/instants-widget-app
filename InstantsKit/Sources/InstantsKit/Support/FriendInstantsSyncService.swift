import Foundation
import Supabase

/// Pulls the signed-in user's friends + their current instants from
/// Supabase, downloads each photo, and writes the result into the App
/// Group cache the widget reads from (see `AppGroupStore`, `ImageCache`).
/// This is the piece that turns the widget from "wired but empty" (Phase
/// 1 scaffold) into something showing real data.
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

    /// Fetches every accepted friend (even ones with no photo yet — the
    /// widget's friend-picker needs to list them regardless), downloads
    /// whichever ones have a current instant, caches the images, and
    /// writes the combined result to the App Group store. Returns what it
    /// wrote, for callers that want to show sync state in the UI.
    @discardableResult
    public func sync() async throws -> [FriendInstant] {
        guard let me = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }

        let friendships = try await FriendshipRepository.shared.fetchFriends()
        let friends = friendships.map { $0.otherProfile(currentUserID: me) }
        guard !friends.isEmpty else {
            AppGroupStore.saveFriendInstants([])
            return []
        }

        let friendIDs = friends.map(\.id)
        // Newest first, then keep only the first (= latest) row per
        // friend — a person can now have multiple instants over time
        // (see InstantRepository.postInstant, which stopped deleting the
        // previous one so a history is kept), but the widget only ever
        // shows their current one.
        let instants: [Instant] = try await client
            .from("instants")
            .select()
            .in("user_id", values: friendIDs)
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
                // No photo yet — still include them so the widget's
                // friend-picker can offer them as a choice.
                results.append(FriendInstant(friend: friend, instant: nil, cachedImageFileName: nil))
                continue
            }
            let fileName = try? await downloadAndCache(instant)
            results.append(FriendInstant(friend: friend, instant: instant, cachedImageFileName: fileName))
        }

        AppGroupStore.saveFriendInstants(results)
        return results
    }

    private func downloadAndCache(_ instant: Instant) async throws -> String {
        let signedURL = try await client.storage
            .from(Self.bucket)
            .createSignedURL(path: instant.storagePath, expiresIn: Self.signedURLExpirySeconds)
        let (data, _) = try await URLSession.shared.data(from: signedURL)
        return try ImageCache.store(data, forInstantID: instant.id)
    }
}
