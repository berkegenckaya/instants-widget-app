import Foundation

/// A `friendships` row with both sides' profiles embedded, via a PostgREST
/// foreign-key join (`FriendshipRepository.embedSelect`). Exists because
/// the UI never wants a bare friendship row — it always needs to show
/// *who* the other person is.
public struct FriendshipWithProfiles: Codable, Identifiable, Sendable {
    public let id: UUID
    public let status: Friendship.Status
    public let createdAt: Date
    public let requester: Profile
    public let addressee: Profile

    public enum CodingKeys: String, CodingKey {
        case id
        case status
        case createdAt = "created_at"
        case requester
        case addressee
    }

    /// The profile that isn't the signed-in user — the "friend" from
    /// their point of view, regardless of who originally sent the request.
    public func otherProfile(currentUserID: UUID) -> Profile {
        currentUserID == requester.id ? addressee : requester
    }
}
