import Foundation
import Observation
import Supabase

/// One row of the in-app inbox (`notifications`, migration `00021`).
/// Written server-side by triggers — the same events that send pushes —
/// so the inbox is complete even when a push never arrives.
public struct AppNotification: Decodable, Identifiable, Hashable, Sendable {
    public enum Kind: String, Decodable, Sendable {
        case newInstant = "new_instant"
        case friendRequest = "friend_request"
        case friendAccepted = "friend_accepted"
        case reaction
        case reply
    }

    public let id: UUID
    public let type: String
    public let instantID: UUID?
    public let body: String?
    public let createdAt: Date
    public var readAt: Date?
    public let actor: Profile?

    public var kind: Kind? { Kind(rawValue: type) }
    public var isUnread: Bool { readAt == nil }

    enum CodingKeys: String, CodingKey {
        case id, type, body, actor
        case instantID = "instant_id"
        case createdAt = "created_at"
        case readAt = "read_at"
    }
}

public final class NotificationRepository: Sendable {
    public static let shared = NotificationRepository()

    private var client: SupabaseClient { SupabaseService.shared.client }

    private init() {}

    /// Most recent first.
    public func fetchRecent(limit: Int = 60) async throws -> [AppNotification] {
        guard let me = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }
        return try await client
            .from("notifications")
            .select("id, type, instant_id, body, created_at, read_at, actor:profiles!notifications_actor_id_fkey(*)")
            .eq("recipient_id", value: me)
            .order("created_at", ascending: false)
            .limit(limit)
            .execute()
            .value
    }

    public func unreadCount() async throws -> Int {
        guard let me = AuthService.shared.currentUserID else { return 0 }
        let response = try await client
            .from("notifications")
            .select("id", head: true, count: .exact)
            .eq("recipient_id", value: me)
            .is("read_at", value: nil)
            .execute()
        return response.count ?? 0
    }

    public func markAllRead() async throws {
        guard let me = AuthService.shared.currentUserID else { return }
        struct Payload: Encodable { let read_at: Date }
        _ = try await client
            .from("notifications")
            .update(Payload(read_at: .now))
            .eq("recipient_id", value: me)
            .is("read_at", value: nil)
            .execute()
    }
}

/// The unread count behind the inbox bell, shared app-wide. Refreshed on
/// launch, when the app returns to the foreground, when a push arrives,
/// and after the inbox is opened.
@MainActor
@Observable
public final class InboxBadge {
    public static let shared = InboxBadge()

    public private(set) var unreadCount = 0

    private init() {}

    public func refresh() async {
        if let count = try? await NotificationRepository.shared.unreadCount() {
            unreadCount = count
        }
    }

    public func clear() {
        unreadCount = 0
    }
}
