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
    /// How the caption is drawn (see `CaptionStyle`, migration `00020`).
    /// Stored raw so an unknown future value from a newer app version
    /// decodes fine and simply falls back to the plain style.
    public var captionKind: String?
    public var captionColor: String?
    public var captionRating: Int?

    public enum CodingKeys: String, CodingKey {
        case id
        case userID = "user_id"
        case storagePath = "storage_path"
        case caption
        case createdAt = "created_at"
        case captionKind = "caption_kind"
        case captionColor = "caption_color"
        case captionRating = "caption_rating"
    }

    public init(
        id: UUID,
        userID: UUID,
        storagePath: String,
        caption: String? = nil,
        createdAt: Date = .now,
        captionKind: String? = nil,
        captionColor: String? = nil,
        captionRating: Int? = nil
    ) {
        self.id = id
        self.userID = userID
        self.storagePath = storagePath
        self.caption = caption
        self.createdAt = createdAt
        self.captionKind = captionKind
        self.captionColor = captionColor
        self.captionRating = captionRating
    }

    /// The caption as a drawable style, or nil when there's nothing to
    /// show (no text and not a rating-only review).
    public var captionStyle: CaptionStyle? {
        CaptionStyle(kindRaw: captionKind, colorRaw: captionColor, rating: captionRating, text: caption)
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
