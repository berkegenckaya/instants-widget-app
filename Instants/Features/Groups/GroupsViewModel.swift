import Foundation
import InstantsKit
import Observation

@MainActor
@Observable
final class GroupsViewModel {
    private(set) var groups: [GroupWithMembers] = []
    private(set) var friends: [Profile] = []
    var isLoading = false
    var errorMessage: String?

    func load() async {
        errorMessage = nil
        isLoading = true
        defer { isLoading = false }
        do {
            guard let me = AuthService.shared.currentUserID else { return }
            async let fetchedGroups = GroupRepository.shared.fetchMyGroupsWithMembers()
            async let fetchedFriendships = FriendshipRepository.shared.fetchFriends()
            let (groupsResult, friendshipsResult) = try await (fetchedGroups, fetchedFriendships)
            groups = groupsResult
            friends = friendshipsResult.map { $0.otherProfile(currentUserID: me) }
        } catch is CancellationError {
            // See FriendsFeedViewModel.load() — WidgetSetupView now runs
            // this alongside a sibling `.task`, and it's reachable from a
            // pull-to-refresh too, so a cancelled in-flight load is
            // expected here, not a real error.
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func createGroup(name: String) async {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        do {
            _ = try await GroupRepository.shared.createGroup(name: trimmed)
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func toggleMember(_ friend: Profile, in group: GroupWithMembers) async {
        do {
            if group.members.contains(where: { $0.id == friend.id }) {
                try await GroupRepository.shared.removeMember(groupID: group.group.id, friendID: friend.id)
            } else {
                try await GroupRepository.shared.addMember(groupID: group.group.id, friendID: friend.id)
            }
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deleteGroup(_ group: GroupWithMembers) async {
        guard !group.group.isDefault else { return }
        do {
            try await GroupRepository.shared.deleteGroup(group.group.id)
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
