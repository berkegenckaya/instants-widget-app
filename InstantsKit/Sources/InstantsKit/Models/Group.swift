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
    /// Defaults to a zeroed streak (never posted-together yet) for groups
    /// with no `group_streaks` row — see `GroupRepository.fetchStreaks`.
    public var streak: GroupStreak

    public init(group: Group, members: [Profile], streak: GroupStreak? = nil) {
        self.group = group
        self.members = members
        self.streak = streak ?? GroupStreak(groupID: group.id, currentStreak: 0)
    }
}

/// Mirrors the `group_streaks` table — "did every member of this group
/// post at least one instant on the same calendar day" evaluated once a
/// day by a Supabase cron job (`public.evaluate_group_streaks()`, see
/// migration `00012`). Deliberately not computed client-side: it needs a
/// stable notion of "yesterday was completed" that survives across every
/// device/session, which only a server-side job can own. See
/// `FriendInstantsSyncService.visibilityWindow`'s doc comment for why
/// this 24h calendar-day window is intentionally separate from the 2h
/// widget/feed visibility window.
/// Deliberately omits `last_completed_date` (a plain SQL `date`, not
/// `timestamptz`) — the client never needs it, and it would need a
/// separate non-ISO8601 date-decoding strategy just for this one column.
/// `GroupRepository.fetchStreaks` selects only `group_id, current_streak`
/// to match.
public struct GroupStreak: Codable, Hashable, Sendable {
    public let groupID: UUID
    public var currentStreak: Int

    public enum CodingKeys: String, CodingKey {
        case groupID = "group_id"
        case currentStreak = "current_streak"
    }

    public init(groupID: UUID, currentStreak: Int) {
        self.groupID = groupID
        self.currentStreak = currentStreak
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
