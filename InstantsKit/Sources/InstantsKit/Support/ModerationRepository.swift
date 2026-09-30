import Foundation
import Supabase

public enum ReportReason: String, CaseIterable, Sendable {
    case spam
    case inappropriate
    case harassment
    case other

    public var title: String {
        switch self {
        case .spam: "Spam"
        case .inappropriate: "Inappropriate photo"
        case .harassment: "Harassment"
        case .other: "Something else"
        }
    }
}

public struct BlockedUser: Decodable, Identifiable, Sendable {
    public let blocked: Profile
    public var id: UUID { blocked.id }
}

/// Reports and blocks (App Review Guideline 1.2). Blocking also removes
/// any friendship, so the blocked person disappears from the feed and
/// widget on the next sync; the `00010` RLS policy stops them re-adding.
public final class ModerationRepository: Sendable {
    public static let shared = ModerationRepository()

    private var client: SupabaseClient { SupabaseService.shared.client }

    private init() {}

    public func report(userID: UUID, instantID: UUID?, reason: ReportReason) async throws {
        guard let me = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }
        struct Payload: Encodable {
            let reporter_id: UUID
            let reported_user_id: UUID
            let instant_id: UUID?
            let reason: String
        }
        _ = try await client
            .from("reports")
            .insert(Payload(reporter_id: me, reported_user_id: userID, instant_id: instantID, reason: reason.rawValue))
            .execute()
    }

    public func block(userID: UUID) async throws {
        guard let me = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }
        struct Payload: Encodable {
            let blocker_id: UUID
            let blocked_id: UUID
        }
        _ = try await client
            .from("blocks")
            .upsert(Payload(blocker_id: me, blocked_id: userID))
            .execute()

        struct Row: Decodable { let id: UUID; let status: String }
        let rows: [Row] = try await client
            .from("friendships")
            .select("id,status")
            .or("and(requester_id.eq.\(me),addressee_id.eq.\(userID)),and(requester_id.eq.\(userID),addressee_id.eq.\(me))")
            .execute()
            .value
        for row in rows {
            if row.status == "accepted" {
                try await FriendshipRepository.shared.removeFriend(friendshipID: row.id, otherUserID: userID)
            } else {
                _ = try await client.from("friendships").delete().eq("id", value: row.id).execute()
            }
        }
    }

    public func unblock(userID: UUID) async throws {
        guard let me = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }
        _ = try await client
            .from("blocks")
            .delete()
            .eq("blocker_id", value: me)
            .eq("blocked_id", value: userID)
            .execute()
    }

    public func fetchBlocked() async throws -> [BlockedUser] {
        guard let me = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }
        return try await client
            .from("blocks")
            .select("blocked:profiles!blocks_blocked_id_fkey(*)")
            .eq("blocker_id", value: me)
            .execute()
            .value
    }
}
