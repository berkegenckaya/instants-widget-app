import SwiftUI
import InstantsKit

/// Add/remove members from one group. Reads the live group state from
/// `viewModel.groups` by id (rather than holding its own copy) so it
/// reflects changes immediately after each toggle, since
/// `GroupsViewModel.toggleMember` reloads everything.
struct GroupDetailView: View {
    let viewModel: GroupsViewModel
    let groupID: UUID
    @Environment(\.dismiss) private var dismiss

    init(viewModel: GroupsViewModel, group: GroupWithMembers) {
        self.viewModel = viewModel
        self.groupID = group.group.id
    }

    private var group: GroupWithMembers? {
        viewModel.groups.first { $0.id == groupID }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if let group {
                    section(title: "Members") {
                        if viewModel.friends.isEmpty {
                            Text("You don't have any friends to add yet.")
                                .font(.subheadline)
                                .foregroundStyle(Theme.fog)
                        } else {
                            ForEach(viewModel.friends) { friend in
                                memberRow(friend, isMember: group.members.contains { $0.id == friend.id }, group: group)
                            }
                        }
                    }

                    if !group.group.isDefault {
                        Button("Delete Group") {
                            Task {
                                await viewModel.deleteGroup(group)
                                dismiss()
                            }
                        }
                        .foregroundStyle(.red)
                    }
                }
            }
            .padding(20)
        }
        .background(Theme.carbon)
        .navigationTitle(group?.group.name ?? "Group")
    }

    private func memberRow(_ friend: Profile, isMember: Bool, group: GroupWithMembers) -> some View {
        HStack(spacing: 12) {
            InitialsAvatar(username: friend.username)
            Text(friend.username)
                .foregroundStyle(Theme.bone)
            Spacer()
            Button(isMember ? "Remove" : "Add") {
                Task { await viewModel.toggleMember(friend, in: group) }
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(isMember ? Theme.fog : Theme.bone)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .background(Theme.slate)
        .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
    }

    private func section<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.fog)
            VStack(spacing: 8) {
                content()
            }
        }
    }
}
