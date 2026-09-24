import SwiftUI
import InstantsKit

struct GroupsView: View {
    @State private var viewModel = GroupsViewModel()
    @State private var newGroupName = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                createSection

                section(title: "Groups") {
                    if viewModel.groups.isEmpty {
                        Text("No groups yet.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.fog)
                    } else {
                        ForEach(viewModel.groups) { group in
                            NavigationLink {
                                GroupDetailView(viewModel: viewModel, group: group)
                            } label: {
                                groupRow(group)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if let errorMessage = viewModel.errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
            .padding(20)
        }
        .background(Theme.carbon)
        .navigationTitle("Groups")
        .task { await viewModel.load() }
        .refreshable { await viewModel.load() }
    }

    private var createSection: some View {
        HStack {
            TextField(
                "",
                text: $newGroupName,
                prompt: Text("New group name").foregroundStyle(Theme.fog)
            )
            .foregroundStyle(Theme.bone)
            .padding(12)
            .background(Theme.slate)
            .overlay(
                RoundedRectangle(cornerRadius: Theme.controlRadius)
                    .stroke(Theme.line, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))

            Button("Add") {
                Task {
                    await viewModel.createGroup(name: newGroupName)
                    newGroupName = ""
                }
            }
            .foregroundStyle(Theme.carbon)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Theme.bone)
            .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
            .disabled(newGroupName.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private func groupRow(_ group: GroupWithMembers) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(group.group.name)
                        .foregroundStyle(Theme.bone)
                    if group.group.isDefault {
                        Text("Default")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Theme.fog)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Theme.carbon)
                            .clipShape(Capsule())
                    }
                }
                Text("\(group.members.count) \(group.members.count == 1 ? "friend" : "friends")")
                    .font(.caption)
                    .foregroundStyle(Theme.fog)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(Theme.fog)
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

#Preview {
    NavigationStack {
        GroupsView()
    }
}
