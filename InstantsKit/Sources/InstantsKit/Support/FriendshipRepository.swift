import Foundation
import Supabase

/// Reads/writes the `friendships` table. RLS (see
/// supabase/migrations/00001_init.sql) already restricts every one of
/// these calls to rows the signed-in user is actually a participant in —
/// this repository doesn't re-check that client-side, per CLAUDE.md's
/// "fix the RLS policy, not an app-side check" rule.
public final class FriendshipRepository: Sendable {
    public static let shared = FriendshipRepository()

    private var client: SupabaseClient { SupabaseService.shared.client }

    private init() {}

    /// PostgREST embedded-resource select, joining both sides of a
    /// friendship to their `profiles` row via the (Postgres-default-named)
    /// foreign keys. Shared by every query below so the shape stays
    /// consistent.
    private static let embedSelect = """
    *, requester:profiles!friendships_requester_id_fkey(*), addressee:profiles!friendships_addressee_id_fkey(*)
    """

    // Raw snake_case field names on purpose here (matching the DB columns
    // directly) — these are one-off wire payloads, not app-facing models,
    // so a custom CodingKeys mapping would be pure overhead.
    private struct NewFriendshipPayload: Encodable {
        let requester_id: UUID
        let addressee_id: UUID
        let status: String
    }

    private struct AcceptPayload: Encodable {
        let status: String
        let responded_at: Date
    }

    /// If `addresseeID` already sent *you* a pending request, this accepts
    /// it instead of creating a second, reverse-direction row (which is
    /// how the "same friend listed twice" crash used to start). Returns
    /// true when that happened, i.e. you're now friends.
    @discardableResult
    public func sendRequest(to addresseeID: UUID) async throws -> Bool {
        guard let me = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }
        struct Row: Decodable { let id: UUID }
        let reverse: [Row] = try await client
            .from("friendships")
            .select("id")
            .eq("requester_id", value: addresseeID)
            .eq("addressee_id", value: me)
            .eq("status", value: "pending")
            .execute()
            .value
        if let existing = reverse.first {
            try await respond(to: existing.id, accept: true, otherUserID: addresseeID)
            return true
        }
        _ = try await client
            .from("friendships")
            .insert(NewFriendshipPayload(requester_id: me, addressee_id: addresseeID, status: "pending"))
            .execute()
        return false
    }

    /// Accepting sets status to `accepted`; declining just deletes the
    /// row — there's no `declined` status (see the schema), so the
    /// simplest correct behavior is "as if it was never sent," letting
    /// either person try again later.
    public func respond(to friendshipID: UUID, accept: Bool, otherUserID: UUID) async throws {
        if accept {
            _ = try await client
                .from("friendships")
                .update(AcceptPayload(status: "accepted", responded_at: .now))
                .eq("id", value: friendshipID)
                .execute()
            // Mutual default-group membership — see migration
            // 00006's two extra RLS policies for why this needs to be
            // two separate inserts, neither of which the *other* party
            // could do on this user's behalf. Best-effort: a friendship
            // is still valid without it, just won't show up in the
            // default "All Friends" share until someone re-syncs.
            try? await addEachOtherToDefaultGroups(otherUserID: otherUserID)
        } else {
            _ = try await client
                .from("friendships")
                .delete()
                .eq("id", value: friendshipID)
                .execute()
        }
    }

    /// Adds the signed-in user to `otherUserID`'s default group (self-
    /// insert, allowed by the migration's "add themselves to a friend's
    /// default group" policy) and `otherUserID` to the signed-in user's
    /// own default group (owner-insert, the existing policy) — together,
    /// this is what makes "just accept a friend request" keep the old
    /// zero-config "friends see my stuff" behavior working under the new
    /// group-scoped sharing model.
    private func addEachOtherToDefaultGroups(otherUserID: UUID) async throws {
        guard let me = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }
        async let myDefaultGroup = GroupRepository.shared.ensureDefaultGroup()
        async let theirDefaultGroup = GroupRepository.shared.fetchFriendsDefaultGroup(ownerID: otherUserID)
        let (mine, theirs) = try await (myDefaultGroup, theirDefaultGroup)

        try? await GroupRepository.shared.addMember(groupID: mine.id, friendID: otherUserID)
        if let theirs {
            try? await GroupRepository.shared.addMember(groupID: theirs.id, friendID: me)
        }
    }

    /// Unfriends `otherUserID` — deletes the friendship row (needs the
    /// `00009` delete policy; see that migration's comment for why this
    /// was silently broken even for declining, before this) and best-
    /// effort undoes the mutual default-group membership `respond
    /// (accept:)` set up: removes `otherUserID` from any group *I* own,
    /// and removes myself from their default group (the only one of
    /// their groups I can discover the id of — see the "friends can
    /// read each other's default group" RLS policy; a group they added
    /// me to manually that I don't own isn't otherwise visible to my
    /// client at all today, so it's out of scope here, not silently
    /// skipped).
    public func removeFriend(friendshipID: UUID, otherUserID: UUID) async throws {
        // `groups`' "friends can read each other's default group" RLS
        // policy requires an *accepted* friendship to still exist — so
        // their default group id has to be looked up before the
        // friendship row is deleted below, not after.
        let theirDefaultGroup = try? await GroupRepository.shared.fetchFriendsDefaultGroup(ownerID: otherUserID)

        _ = try await client
            .from("friendships")
            .delete()
            .eq("id", value: friendshipID)
            .execute()

        try? await removeEachOtherFromDefaultGroups(otherUserID: otherUserID, theirDefaultGroup: theirDefaultGroup)
    }

    private func removeEachOtherFromDefaultGroups(otherUserID: UUID, theirDefaultGroup: Group?) async throws {
        let myGroups = try await GroupRepository.shared.fetchMyGroups()
        for group in myGroups {
            try? await GroupRepository.shared.removeMember(groupID: group.id, friendID: otherUserID)
        }
        if let theirDefaultGroup, let me = AuthService.shared.currentUserID {
            try? await GroupRepository.shared.removeMember(groupID: theirDefaultGroup.id, friendID: me)
        }
    }

    public func fetchIncomingRequests() async throws -> [FriendshipWithProfiles] {
        guard let me = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }
        return try await client
            .from("friendships")
            .select(Self.embedSelect)
            .eq("addressee_id", value: me)
            .eq("status", value: "pending")
            .execute()
            .value
    }

    public func fetchFriends() async throws -> [FriendshipWithProfiles] {
        guard let me = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }
        return try await client
            .from("friendships")
            .select(Self.embedSelect)
            .or("requester_id.eq.\(me),addressee_id.eq.\(me)")
            .eq("status", value: "accepted")
            .execute()
            .value
    }

    /// Accepted friends as profiles, one per person. Before migration
    /// `00018` two people could end up with two accepted rows (A→B and
    /// B→A), which listed a friend twice and crashed code keying a
    /// dictionary by friend id — deduplicated here as well so an existing
    /// duplicate can't do that again.
    public func fetchFriendProfiles() async throws -> [Profile] {
        guard let me = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }
        var seen = Set<UUID>()
        return try await fetchFriends()
            .map { $0.otherProfile(currentUserID: me) }
            .filter { seen.insert($0.id).inserted }
    }

    /// Usernames the signed-in user has already sent a pending request to
    /// — used so search results can show "Requested" instead of "Add".
    public func fetchOutgoingPendingAddresseeIDs() async throws -> Set<UUID> {
        guard let me = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }
        struct Row: Decodable { let addressee_id: UUID }
        let rows: [Row] = try await client
            .from("friendships")
            .select("addressee_id")
            .eq("requester_id", value: me)
            .eq("status", value: "pending")
            .execute()
            .value
        return Set(rows.map(\.addressee_id))
    }
}
