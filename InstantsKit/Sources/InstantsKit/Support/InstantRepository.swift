import Foundation
import Supabase

/// Posts and reads `instants` rows + their Storage objects.
public final class InstantRepository: Sendable {
    public static let shared = InstantRepository()

    private var client: SupabaseClient { SupabaseService.shared.client }
    private static let bucket = "instant-photos"

    private init() {}

    private struct NewInstantPayload: Encodable {
        let user_id: UUID
        let storage_path: String
        let caption: String?
    }

    private struct NewSharePayload: Encodable {
        let instant_id: UUID
        let group_id: UUID
    }

    /// Uploads a photo as a new instant, shared to exactly the groups
    /// passed in `groupIDs` — this is the audience-control mechanism
    /// (see migration `00006` and CLAUDE.md's Friend Groups changelog
    /// entry): nobody sees it unless they're a member of one of these
    /// groups. Every post is kept — v1 briefly deleted the previous
    /// instant on each new post; changed so a user's past instants stay
    /// visible as history (see `fetchMyInstants`) instead of being
    /// discarded. The widget/friend view still only ever shows the
    /// *latest visible* one per person — see `FriendInstantsSyncService`.
    public func postInstant(imageData: Data, caption: String?, groupIDs: [UUID]) async throws {
        guard let me = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }

        let path = "\(me.uuidString)/\(UUID().uuidString).jpg"
        _ = try await client.storage.from(Self.bucket).upload(
            path,
            data: imageData,
            options: FileOptions(contentType: "image/jpeg")
        )

        let trimmedCaption = caption?.trimmingCharacters(in: .whitespacesAndNewlines)
        let inserted: Instant = try await client
            .from("instants")
            .insert(NewInstantPayload(
                user_id: me,
                storage_path: path,
                caption: (trimmedCaption?.isEmpty ?? true) ? nil : trimmedCaption
            ))
            .select()
            .single()
            .execute()
            .value

        guard !groupIDs.isEmpty else { return }
        let shares = groupIDs.map { NewSharePayload(instant_id: inserted.id, group_id: $0) }
        _ = try await client.from("instant_shares").insert(shares).execute()
    }

    /// The signed-in user's own instants, newest first — the Profile
    /// screen's history list.
    public func fetchMyInstants() async throws -> [Instant] {
        guard let me = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }
        return try await client
            .from("instants")
            .select()
            .eq("user_id", value: me)
            .order("created_at", ascending: false)
            .execute()
            .value
    }

    /// A short-lived signed URL for displaying one instant's photo
    /// on-demand (the Profile history list, say) — not cached to the App
    /// Group the way the widget's photos are, since this isn't data the
    /// widget needs.
    public func signedURL(for instant: Instant, expiresInSeconds: Int = 300) async throws -> URL {
        try await client.storage
            .from(Self.bucket)
            .createSignedURL(path: instant.storagePath, expiresIn: expiresInSeconds)
    }
}
