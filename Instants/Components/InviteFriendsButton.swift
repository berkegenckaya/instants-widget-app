import SwiftUI
import InstantsKit

/// The app's only growth loop today — searching by username (see
/// `FriendsView`) only finds people who've already installed. Shares an
/// invite message via the system share sheet instead of a custom
/// `UIActivityViewController` bridge; `ShareLink` handles that natively.
struct InviteFriendsButton: View {
    @State private var myUsername: String?

    var body: some View {
        ShareLink(item: AppConfig.appStoreURLPlaceholder, message: Text(message)) {
            HStack(spacing: 8) {
                Image(systemName: "person.badge.plus")
                Text("Invite friends")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.bone)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(Theme.slate)
            .overlay(
                RoundedRectangle(cornerRadius: Theme.controlRadius)
                    .stroke(Theme.line, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
        }
        .task {
            myUsername = try? await ProfileRepository.shared.fetchOwnProfile()?.username
        }
    }

    private var message: String {
        if let myUsername {
            "Come see my instants — add me on Instants, I'm @\(myUsername)."
        } else {
            "Come see my instants on Instants."
        }
    }
}
