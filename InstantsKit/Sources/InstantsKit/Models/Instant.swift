import Foundation

/// Mirrors the `instants` table: a user's current photo. v1 keeps only the
/// latest instant per user (no history/feed, no expiry) — matches the
/// Locket-style "always shows their newest photo" model described in the
/// plan's Data Model section.
public struct Instant: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public let userID: UUID
    public var storagePath: String
    public var createdAt: Date

    public enum CodingKeys: String, CodingKey {
        case id
        case userID = "user_id"
        case storagePath = "storage_path"
        case createdAt = "created_at"
    }

    public init(id: UUID, userID: UUID, storagePath: String, createdAt: Date = .now) {
        self.id = id
        self.userID = userID
        self.storagePath = storagePath
        self.createdAt = createdAt
    }
}

/// What the widget actually needs to render: a friend's identity plus their
/// latest cached instant image. Assembled by the app (or timeline provider)
/// from `Profile` + `Instant` + a locally cached image file, and written
/// into the App Group store — see `AppGroupStore` and `ImageCache`.
public struct FriendInstant: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID { friend.id }
    public let friend: Profile
    public let instant: Instant?
    /// File name of the cached image inside the shared App Group container,
    /// if one has been downloaded yet. Nil means "no photo cached locally" —
    /// the widget should show its empty state, not attempt a network fetch.
    public var cachedImageFileName: String?

    public init(friend: Profile, instant: Instant?, cachedImageFileName: String? = nil) {
        self.friend = friend
        self.instant = instant
        self.cachedImageFileName = cachedImageFileName
    }
}
