import Foundation
import Supabase

/// A private reply to an instant — only its sender and the instant's
/// poster can read it (migration `00021`).
public struct InstantReply: Decodable, Identifiable, Sendable {
    public let id: UUID
    public let body: String
    public let emoji: String?
    public let createdAt: Date
    public let sender: Profile

    enum CodingKeys: String, CodingKey {
        case id, body, emoji, sender
        case createdAt = "created_at"
    }
}

public final class ReplyRepository: Sendable {
    public static let shared = ReplyRepository()

    /// Mirrors the `instant_replies.body` check constraint.
    public static let maxLength = 200

    private var client: SupabaseClient { SupabaseService.shared.client }

    private init() {}

    /// `body` is trimmed and clamped (in Unicode scalars, like the server
    /// counts). Throws on an empty body.
    public func send(to instantID: UUID, body: String, emoji: String?) async throws {
        guard let me = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }
        let trimmed = Self.clamped(body.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !trimmed.isEmpty else { return }
        struct Payload: Encodable {
            let instant_id: UUID
            let sender_id: UUID
            let body: String
            let emoji: String?
        }
        _ = try await client
            .from("instant_replies")
            .insert(Payload(instant_id: instantID, sender_id: me, body: trimmed, emoji: emoji))
            .execute()
    }

    /// Replies on one of the signed-in user's own instants, oldest first.
    public func replies(to instantID: UUID) async throws -> [InstantReply] {
        try await client
            .from("instant_replies")
            .select("id, body, emoji, created_at, sender:profiles!instant_replies_sender_id_fkey(*)")
            .eq("instant_id", value: instantID)
            .order("created_at", ascending: true)
            .execute()
            .value
    }

    public static func clamped(_ text: String) -> String {
        guard text.unicodeScalars.count > maxLength else { return text }
        var result = ""
        var count = 0
        for character in text {
            let size = character.unicodeScalars.count
            guard count + size <= maxLength else { break }
            result.append(character)
            count += size
        }
        return result
    }
}
