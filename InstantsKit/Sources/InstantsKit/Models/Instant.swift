import Foundation

/// Mirrors the `instants` table: a user's current photo. v1 keeps only the
/// latest instant per user (no history/feed, no expiry) — matches the
/// Locket-style "always shows their newest photo" model described in the
/// plan's Data Model section.
public struct Instant: Codable, Identifiable, Hashable, Sendable {
    /// Server-enforced max length — keep in sync with the
    /// `instants_caption_length` check constraint in the migration.
    ///
    /// Counted in Unicode scalars, which is what Postgres' `char_length`
    /// counts — *not* Swift's `String.count` (grapheme clusters). A family
    /// emoji is 1 grapheme but 7 scalars, so a caption that looked like it
    /// fit could be rejected by the server after the photo had already
    /// been uploaded. Use `clampedCaption(_:)` to enforce it.
    public static let maxCaptionLength = 60

    /// `text` cut to at most `maxCaptionLength` Unicode scalars, dropping
    /// whole characters from the end (never half an emoji).
    public static func clampedCaption(_ text: String) -> String {
        guard text.unicodeScalars.count > maxCaptionLength else { return text }
        var result = ""
        var scalarCount = 0
        for character in text {
            let size = character.unicodeScalars.count
            guard scalarCount + size <= maxCaptionLength else { break }
            result.append(character)
            scalarCount += size
        }
        return result
    }

    public let id: UUID
    public let userID: UUID
    public var storagePath: String
    /// Optional short caption or emoji, shown as an overlay at the bottom
    /// of the photo — never as a separate text element. Nil/empty means
    /// no overlay is drawn at all.
    public var caption: String?
    public var createdAt: Date

    public enum CodingKeys: String, CodingKey {
        case id
        case userID = "user_id"
        case storagePath = "storage_path"
        case caption
        case createdAt = "created_at"
    }

    public init(id: UUID, userID: UUID, storagePath: String, caption: String? = nil, createdAt: Date = .now) {
        self.id = id
        self.userID = userID
        self.storagePath = storagePath
        self.caption = caption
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
