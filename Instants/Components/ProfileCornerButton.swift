import SwiftUI
import InstantsKit

/// The corner avatar button that opens `ProfileView` as a sheet —
/// Locket-style, but as of the 2026-09-28 changelog entry it's meant to
/// appear on every main screen like a persistent nav-bar element, not
/// just the Social tab. Add `.toolbar { ToolbarItem(placement:
/// .topBarTrailing) { ProfileCornerButton() } }` to each tab root.
///
/// `.buttonStyle(.plain)` matters here, not just cosmetically — without
/// it, the default button style adds its own padding/backdrop around
/// the label in a toolbar, which is what made the avatar look inset
/// with visible side padding instead of filling its circle edge-to-edge.
struct ProfileCornerButton: View {
    @State private var ownProfile: Profile?
    @State private var showingProfile = false

    var body: some View {
        Button {
            showingProfile = true
        } label: {
            if let ownProfile {
                AvatarView(profile: ownProfile, size: 30)
            } else {
                Image(systemName: "person.crop.circle")
                    .font(.system(size: 30))
                    .foregroundStyle(Theme.fog)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Profile")
        .task { ownProfile = try? await ProfileRepository.shared.fetchOwnProfile() }
        .sheet(isPresented: $showingProfile, onDismiss: {
            Task { ownProfile = try? await ProfileRepository.shared.fetchOwnProfile() }
        }) {
            NavigationStack {
                ProfileView()
            }
        }
    }
}
