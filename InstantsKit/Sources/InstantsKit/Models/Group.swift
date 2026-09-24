import Foundation

/// Mirrors the `groups` table — a named, owner-scoped subset of the
/// owner's friends. Serves two roles: audience control (which group(s) a
/// posted instant is shared to) and widget display scope (a widget shows
/// one group's members, cycling on tap). See CLAUDE.md "Product
/// Positioning" / the Friend Groups changelog entry for the full model.
public struct Group: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public let ownerID: UUID
    public var name: String
    /// The auto-provisioned "All Friends" group every user gets at
    /// signup — not user-deletable, kept in sync with accepted
    /// friendships so the old "friends just see everything" behavior
    /// keeps working with zero extra taps. See
    /// `ProfileRepository.claimUsername` and
    /// `FriendshipRepository.respond(accept:)`.
    public var isDefault: Bool
    public var createdAt: Date

    public enum CodingKeys: String, CodingKey {
        case id
        case ownerID = "owner_id"
        case name
        case isDefault = "is_default"
        case createdAt = "created_at"
    }

    public init(id: UUID, ownerID: UUID, name: String, isDefault: Bool = false, createdAt: Date = .now) {
        self.id = id
        self.ownerID = ownerID
        self.name = name
        self.isDefault = isDefault
        self.createdAt = createdAt
    }
}

/// A group with its member profiles resolved — what the Groups screen
/// and the capture-flow group picker actually need to render.
public struct GroupWithMembers: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID { group.id }
    public let group: Group
    public let members: [Profile]

    public init(group: Group, members: [Profile]) {
        self.group = group
        self.members = members
    }
}

/// The trimmed-down shape the widget actually needs, written to the App
/// Group cache by `FriendInstantsSyncService` and read by
/// `GroupEntityQuery`/`InstantTimelineProvider` — just member *ids*
/// (resolved against the already-cached `FriendInstant` list), not full
/// profiles, since the widget process never talks to the network.
public struct WidgetGroup: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public let name: String
    public let isDefault: Bool
    public let memberIDs: [UUID]

    public init(id: UUID, name: String, isDefault: Bool, memberIDs: [UUID]) {
        self.id = id
        self.name = name
        self.isDefault = isDefault
        self.memberIDs = memberIDs
    }
}
