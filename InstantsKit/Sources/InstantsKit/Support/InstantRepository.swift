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

    /// Uploads a photo and makes it the signed-in user's current instant.
    /// v1 keeps only one instant per user (see CLAUDE.md "Data model") —
    /// so this deletes any previous instant (row + Storage object) first,
    /// rather than accumulating a history the product doesn't show.
    public func postInstant(imageData: Data, caption: String?) async throws {
        guard let me = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }

        let existing: [Instant] = try await client
            .from("instants")
            .select()
            .eq("user_id", value: me)
            .execute()
            .value

        if !existing.isEmpty {
            let oldPaths = existing.map(\.storagePath)
            // Best-effort — an orphaned Storage object is a cleanup
            // annoyance, not a reason to block posting a new photo.
            _ = try? await client.storage.from(Self.bucket).remove(paths: oldPaths)
            _ = try await client.from("instants").delete().eq("user_id", value: me).execute()
        }

        let path = "\(me.uuidString)/\(UUID().uuidString).jpg"
        _ = try await client.storage.from(Self.bucket).upload(
            path,
            data: imageData,
            options: FileOptions(contentType: "image/jpeg")
        )

        let trimmedCaption = caption?.trimmingCharacters(in: .whitespacesAndNewlines)
        _ = try await client
            .from("instants")
            .insert(NewInstantPayload(
                user_id: me,
                storage_path: path,
                caption: (trimmedCaption?.isEmpty ?? true) ? nil : trimmedCaption
            ))
            .execute()
    }
}
