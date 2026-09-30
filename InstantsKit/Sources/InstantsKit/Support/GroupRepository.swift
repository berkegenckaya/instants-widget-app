import Foundation
import Supabase

/// Reads/writes `groups`, `group_members`, and the default-group
/// provisioning/sync logic — RLS (see
/// supabase/migrations/00006_groups_and_shared_visibility.sql) enforces
/// who can read/write what; this repository doesn't re-check it, per
/// CLAUDE.md's "fix the RLS policy, not an app-side check" rule.
public final class GroupRepository: Sendable {
    public static let shared = GroupRepository()

    private var client: SupabaseClient { SupabaseService.shared.client }

    private init() {}

    public static let defaultGroupName = "All Friends"

    private struct NewGroupPayload: Encodable {
        let owner_id: UUID
        let name: String
        let is_default: Bool
    }

    private struct NewMemberPayload: Encodable {
        let group_id: UUID
        let friend_id: UUID
    }

    // MARK: - Groups

    @discardableResult
    public func createGroup(name: String, isDefault: Bool = false) async throws -> Group {
        guard let me = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }
        return try await client
            .from("groups")
            .insert(NewGroupPayload(owner_id: me, name: name, is_default: isDefault))
            .select()
            .single()
            .execute()
            .value
    }

    public func fetchMyGroups() async throws -> [Group] {
        guard let me = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }
        return try await client
            .from("groups")
            .select()
            .eq("owner_id", value: me)
            .order("created_at", ascending: true)
            .execute()
            .value
    }

    public func deleteGroup(_ groupID: UUID) async throws {
        _ = try await client.from("groups").delete().eq("id", value: groupID).execute()
    }

    /// The signed-in user's own default ("All Friends") group, creating
    /// it if this is the first time it's been needed — called right
    /// after username claim, but idempotent so it's safe to call again.
    @discardableResult
    public func ensureDefaultGroup() async throws -> Group {
        let mine = try await fetchMyGroups()
        if let existing = mine.first(where: \.isDefault) {
            return existing
        }
        return try await createGroup(name: Self.defaultGroupName, isDefault: true)
    }

    /// An accepted friend's default group id — only the default group is
    /// readable this way (see the migration's "friends can read each
    /// other's default group" policy); used solely to add the signed-in
    /// user to it when a friendship is accepted.
    public func fetchFriendsDefaultGroup(ownerID: UUID) async throws -> Group? {
        let rows: [Group] = try await client
            .from("groups")
            .select()
            .eq("owner_id", value: ownerID)
            .eq("is_default", value: true)
            .execute()
            .value
        return rows.first
    }

    // MARK: - Members

    /// PostgREST embed of `group_members` -> `profiles` via the
    /// (Postgres-default-named) foreign key on `friend_id`.
    public func fetchMembers(groupID: UUID) async throws -> [Profile] {
        struct Row: Decodable { let friend: Profile }
        let rows: [Row] = try await client
            .from("group_members")
            .select("friend:profiles!group_members_friend_id_fkey(*)")
            .eq("group_id", value: groupID)
            .execute()
            .value
        return rows.map(\.friend)
    }

    public func addMember(groupID: UUID, friendID: UUID) async throws {
        _ = try await client
            .from("group_members")
            .insert(NewMemberPayload(group_id: groupID, friend_id: friendID))
            .execute()
    }

    public func removeMember(groupID: UUID, friendID: UUID) async throws {
        _ = try await client
            .from("group_members")
            .delete()
            .eq("group_id", value: groupID)
            .eq("friend_id", value: friendID)
            .execute()
    }

    /// Every group the signed-in user owns, with member profiles
    /// resolved — what the Groups screen and the capture-flow group
    /// picker both need.
    ///
    /// One PostgREST request with `group_members -> profiles` embedded,
    /// run concurrently with the batched streaks read — was 2 + N round
    /// trips (groups, then streaks, then one members fetch per group).
    /// Same RLS as `fetchMembers` (the embed goes through the same
    /// `group_members` select policy). Members are ordered by `added_at`
    /// explicitly: that order is the widget's stack order (see
    /// `WidgetStack.members(of:)`), so it must not depend on whatever
    /// order Postgres happens to return rows in.
    public func fetchMyGroupsWithMembers() async throws -> [GroupWithMembers] {
        guard let me = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }
        struct MemberRow: Decodable { let friend: Profile }
        struct Row: Decodable {
            let group: Group
            let members: [Profile]
            enum CodingKeys: String, CodingKey { case group_members }
            init(from decoder: Decoder) throws {
                group = try Group(from: decoder)
                let container = try decoder.container(keyedBy: CodingKeys.self)
                members = try container.decode([MemberRow].self, forKey: .group_members).map(\.friend)
            }
        }
        let rows: [Row] = try await client
            .from("groups")
            .select("*, group_members(added_at, friend:profiles!group_members_friend_id_fkey(*))")
            .eq("owner_id", value: me)
            .order("created_at", ascending: true)
            .order("added_at", ascending: true, referencedTable: "group_members")
            .execute()
            .value
        let streaks = (try? await fetchStreaks(groupIDs: rows.map(\.group.id))) ?? [:]
        return rows.map { row in
            GroupWithMembers(group: row.group, members: row.members, streak: streaks[row.group.id])
        }
    }

    // MARK: - Streaks

    /// Batched read of `group_streaks` (see migration `00012` and
    /// `GroupStreak`'s doc comment) for the given groups, keyed by group
    /// id. A group with no row yet (never evaluated, or evaluated to 0
    /// and reset) simply isn't in the returned dictionary —
    /// `GroupWithMembers.init` fills in a zeroed streak for that case.
    public func fetchStreaks(groupIDs: [UUID]) async throws -> [UUID: GroupStreak] {
        guard !groupIDs.isEmpty else { return [:] }
        let rows: [GroupStreak] = try await client
            .from("group_streaks")
            .select("group_id, current_streak")
            .in("group_id", values: groupIDs)
            .execute()
            .value
        return Dictionary(uniqueKeysWithValues: rows.map { ($0.groupID, $0) })
    }
}
