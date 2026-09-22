import Foundation

/// Mirrors the `friendships` table. A row is created by `requesterID` and
/// targets `addresseeID`; it becomes mutually visible once `status` is
/// `.accepted`. See the RLS policy in supabase/migrations for how this
/// table gates read access to `instants`.
public struct Friendship: Codable, Identifiable, Hashable, Sendable {
    public enum Status: String, Codable, Sendable {
        case pending
        case accepted
        case blocked
    }

    public let id: UUID
    public let requesterID: UUID
    public let addresseeID: UUID
    public var status: Status
    public var createdAt: Date
    public var respondedAt: Date?

    public enum CodingKeys: String, CodingKey {
        case id
        case requesterID = "requester_id"
        case addresseeID = "addressee_id"
        case status
        case createdAt = "created_at"
        case respondedAt = "responded_at"
    }

    public init(id: UUID, requesterID: UUID, addresseeID: UUID, status: Status, createdAt: Date = .now, respondedAt: Date? = nil) {
        self.id = id
        self.requesterID = requesterID
        self.addresseeID = addresseeID
        self.status = status
        self.createdAt = createdAt
        self.respondedAt = respondedAt
    }
}
