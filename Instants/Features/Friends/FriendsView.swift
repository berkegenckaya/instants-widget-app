import SwiftUI
import InstantsKit

struct FriendsView: View {
    @State private var viewModel = FriendsViewModel()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                searchSection

                if !viewModel.incomingRequests.isEmpty {
                    section(title: "Requests") {
                        ForEach(viewModel.incomingRequests) { request in
                            requestRow(request)
                        }
                    }
                }

                section(title: "Friends") {
                    if viewModel.friends.isEmpty {
                        Text("No friends yet — search a username above to add one.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.fog)
                    } else {
                        ForEach(viewModel.friends) { friend in
                            friendRow(friend)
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
        .navigationTitle("Friends")
        .task { await viewModel.loadAll() }
    }

    private var searchSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField(
                "",
                text: Binding(get: { viewModel.searchQuery }, set: { viewModel.searchQuery = $0 }),
                prompt: Text("Search username").foregroundStyle(Theme.fog)
            )
            .foregroundStyle(Theme.bone)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(12)
            .background(Theme.slate)
            .overlay(
                RoundedRectangle(cornerRadius: Theme.controlRadius)
                    .stroke(Theme.line, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))

            ForEach(viewModel.searchResults) { profile in
                searchResultRow(profile)
            }
        }
    }

    private func searchResultRow(_ profile: Profile) -> some View {
        HStack {
            Text(profile.username)
                .foregroundStyle(Theme.bone)
            Spacer()
            if viewModel.friendIDs.contains(profile.id) {
                Text("Friends")
                    .font(.footnote)
                    .foregroundStyle(Theme.fog)
            } else if viewModel.pendingOutgoingIDs.contains(profile.id) {
                Text("Requested")
                    .font(.footnote)
                    .foregroundStyle(Theme.fog)
            } else {
                Button("Add") {
                    Task { await viewModel.sendRequest(to: profile) }
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.bone)
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .background(Theme.slate)
        .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
    }

    private func requestRow(_ request: FriendshipWithProfiles) -> some View {
        HStack {
            Text(request.requester.username)
                .foregroundStyle(Theme.bone)
            Spacer()
            Button("Decline") {
                Task { await viewModel.respond(to: request, accept: false) }
            }
            .font(.footnote)
            .foregroundStyle(Theme.fog)

            Button("Accept") {
                Task { await viewModel.respond(to: request, accept: true) }
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.bone)
        }
        .padding(.vertical, 6)
    }

    private func friendRow(_ friend: Profile) -> some View {
        Text(friend.username)
            .foregroundStyle(Theme.bone)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func section<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.fog)
            VStack(spacing: 1) {
                content()
            }
        }
    }
}

#Preview {
    NavigationStack {
        FriendsView()
    }
}
