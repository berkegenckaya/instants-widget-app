import Foundation

/// Mirrors the `profiles` table (see supabase/migrations). One row per user.
public struct Profile: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public var username: String
    public var displayName: String?
    public var avatarURL: String?
    public var moodEmoji: String?
    public var createdAt: Date

    public enum CodingKeys: String, CodingKey {
        case id
        case username
        case displayName = "display_name"
        case avatarURL = "avatar_url"
        case moodEmoji = "mood_emoji"
        case createdAt = "created_at"
    }

    public init(id: UUID, username: String, displayName: String? = nil, avatarURL: String? = nil, moodEmoji: String? = nil, createdAt: Date = .now) {
        self.id = id
        self.username = username
        self.displayName = displayName
        self.avatarURL = avatarURL
        self.moodEmoji = moodEmoji
        self.createdAt = createdAt
    }
}
