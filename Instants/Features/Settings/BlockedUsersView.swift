import SwiftUI
import InstantsKit

struct BlockedUsersView: View {
    @State private var blocked: [BlockedUser] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                if blocked.isEmpty {
                    Text(isLoading ? "Loading…" : "You haven't blocked anyone.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.fog)
                        .padding(.top, 20)
                }
                ForEach(blocked) { entry in
                    HStack(spacing: 12) {
                        AvatarView(profile: entry.blocked)
                        Text(entry.blocked.username)
                            .foregroundStyle(Theme.bone)
                        Spacer()
                        Button("Unblock") { Task { await unblock(entry) } }
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.bone)
                    }
                    .padding(.vertical, 10)
                    .padding(.horizontal, 12)
                    .background(Theme.slate)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
                }
                if let errorMessage {
                    Text(errorMessage).font(.footnote).foregroundStyle(.red)
                }
            }
            .padding(20)
        }
        .background(Theme.carbon)
        .navigationTitle("Blocked users")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            do {
                blocked = try await ModerationRepository.shared.fetchBlocked()
            } catch {
                errorMessage = error.localizedDescription
            }
            isLoading = false
        }
    }

    private func unblock(_ entry: BlockedUser) async {
        do {
            try await ModerationRepository.shared.unblock(userID: entry.id)
            blocked.removeAll { $0.id == entry.id }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
