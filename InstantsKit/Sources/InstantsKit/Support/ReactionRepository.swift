import Foundation
import Supabase

public struct InstantReactor: Decodable, Identifiable, Sendable {
    public let emoji: String
    public let user: Profile
    public var id: UUID { user.id }
}

/// One emoji reaction per user per instant.
public final class ReactionRepository: Sendable {
    public static let shared = ReactionRepository()

    /// The quick-reaction set shown in the viewer.
    public static let options = ["❤️", "🔥", "😂", "😮", "👏"]

    private var client: SupabaseClient { SupabaseService.shared.client }

    private init() {}

    private struct Payload: Encodable {
        let instant_id: UUID
        let user_id: UUID
        let emoji: String
    }

    public func react(to instantID: UUID, emoji: String) async throws {
        guard let me = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }
        _ = try await client
            .from("instant_reactions")
            .upsert(Payload(instant_id: instantID, user_id: me, emoji: emoji), onConflict: "instant_id,user_id")
            .execute()
    }

    public func removeReaction(from instantID: UUID) async throws {
        guard let me = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }
        _ = try await client
            .from("instant_reactions")
            .delete()
            .eq("instant_id", value: instantID)
            .eq("user_id", value: me)
            .execute()
    }

    /// The signed-in user's own reaction to one instant, if any.
    public func myReaction(to instantID: UUID) async throws -> String? {
        guard let me = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }
        struct Row: Decodable { let emoji: String }
        let rows: [Row] = try await client
            .from("instant_reactions")
            .select("emoji")
            .eq("instant_id", value: instantID)
            .eq("user_id", value: me)
            .execute()
            .value
        return rows.first?.emoji
    }

    /// Everyone's reactions on one of the signed-in user's own instants.
    public func reactors(of instantID: UUID) async throws -> [InstantReactor] {
        try await client
            .from("instant_reactions")
            .select("emoji, user:profiles!instant_reactions_user_id_fkey(*)")
            .eq("instant_id", value: instantID)
            .order("created_at", ascending: false)
            .execute()
            .value
    }

    /// Emoji -> count per instant, for the Profile rows.
    public func summaries(for instantIDs: [UUID]) async throws -> [UUID: [String: Int]] {
        guard !instantIDs.isEmpty else { return [:] }
        struct Row: Decodable { let instant_id: UUID; let emoji: String }
        let rows: [Row] = try await client
            .from("instant_reactions")
            .select("instant_id, emoji")
            .in("instant_id", values: instantIDs)
            .execute()
            .value
        return rows.reduce(into: [:]) { $0[$1.instant_id, default: [:]][$1.emoji, default: 0] += 1 }
    }
}
