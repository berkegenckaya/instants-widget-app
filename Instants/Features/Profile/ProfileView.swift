import SwiftUI
import WidgetKit
import InstantsKit

/// The account/settings sheet reached via the corner avatar button on
/// the Social tab (see `FriendsView`) — not a main tab itself anymore.
/// Modeled on Locket's profile sheet: avatar/name header, friend count +
/// invite, a "Widgets" card grid (one per group), and a general account
/// section. See the 2026-09-27 changelog entry — this used to be a tab
/// that also owned the Calendar/Activity content; that content is now
/// its own "Calendar" tab (`CalendarView`), and this screen absorbed
/// what used to be the separate `SettingsView`.
struct ProfileView: View {
    @State private var profile: Profile?
    @State private var friendCount = 0
    @State private var groupsViewModel = GroupsViewModel()
    @State private var showingCreateGroup = false
    @State private var newGroupName = ""
    @State private var showingMoodPicker = false
    @State private var confirmingSignOut = false
    @State private var confirmingDelete = false
    @State private var isWorking = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header
                friendsRow
                widgetsSection

                section(title: "General") {
                    NavigationLink { EditProfileView() } label: {
                        row { Text("Edit profile") }
                    }
                    NavigationLink { BlockedUsersView() } label: {
                        row { Text("Blocked users") }
                    }
                    NavigationLink { WidgetSetupView() } label: {
                        row { Text("Widget sync status") }
                    }
                }

                section(title: "About") {
                    Link(destination: AppConfig.privacyPolicyURL) {
                        row { Text("Privacy policy") }
                    }
                    Link(destination: AppConfig.termsURL) {
                        row { Text("Terms of service") }
                    }
                    Link(destination: AppConfig.supportURL) {
                        row { Text("Support") }
                    }
                }

                VStack(spacing: 8) {
                    Button("Sign out") { confirmingSignOut = true }
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .foregroundStyle(Theme.bone)
                        .background(Theme.slate)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))

                    Button("Delete account", role: .destructive) { confirmingDelete = true }
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
            .padding(20)
        }
        .background(Theme.carbon)
        .navigationTitle(profile?.username ?? "Profile")
        .navigationBarTitleDisplayMode(.inline)
        .disabled(isWorking)
        .overlay {
            if isWorking { ProgressView().tint(Theme.bone) }
        }
        .task {
            profile = try? await ProfileRepository.shared.fetchOwnProfile()
            friendCount = (try? await FriendshipRepository.shared.fetchFriendProfiles().count) ?? 0
        }
        .task { await groupsViewModel.load() }
        .sheet(isPresented: $showingCreateGroup) { createGroupSheet }
        .sheet(isPresented: $showingMoodPicker) {
            MoodPicker(current: profile?.moodEmoji) { emoji in
                showingMoodPicker = false
                Task { profile = try? await ProfileRepository.shared.updateMood(emoji) }
            }
        }
        .confirmationDialog("Sign out?", isPresented: $confirmingSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { signOut() }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            "Delete your account?",
            isPresented: $confirmingDelete,
            titleVisibility: .visible
        ) {
            Button("Delete account", role: .destructive) { deleteAccount() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently deletes your profile, photos, friends and groups. It can't be undone. If you signed in with Apple, you'll confirm with Apple once more.")
        }
    }

    // MARK: - Header

    @ViewBuilder
    private var header: some View {
        if let profile {
            VStack(spacing: 10) {
                AvatarView(profile: profile, size: 72)
                VStack(spacing: 2) {
                    if let name = profile.displayName, !name.isEmpty {
                        Text(name)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(Theme.bone)
                    }
                    Text("@\(profile.username)")
                        .font(.subheadline)
                        .foregroundStyle(Theme.fog)
                }
                Button {
                    showingMoodPicker = true
                } label: {
                    Group {
                        if let mood = profile.moodEmoji, !mood.isEmpty {
                            Text(mood).font(.system(size: 20))
                        } else {
                            Text("Add mood")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Theme.fog)
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 32)
                    .background(Theme.slate)
                    .overlay(Capsule().stroke(Theme.line, lineWidth: 1))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Mood")
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var friendsRow: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "person.2.fill")
                Text("\(friendCount) \(friendCount == 1 ? "Friend" : "Friends")")
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.bone)
            .padding(.horizontal, 14)
            .frame(height: 40)
            .background(Theme.slate)
            .clipShape(Capsule())

            InviteFriendsButton()
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Widgets

    /// Locket-style "one card per widget audience": the default "All
    /// Friends" group plus any custom groups, each a tappable card that
    /// opens membership editing.
    private var widgetsSection: some View {
        section(title: "Widgets") {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(groupsViewModel.groups) { group in
                    NavigationLink {
                        GroupDetailView(viewModel: groupsViewModel, group: group)
                    } label: {
                        widgetCard(group)
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    showingCreateGroup = true
                } label: {
                    VStack(spacing: 8) {
                        Image(systemName: "plus.circle.fill")
                            .font(.title2)
                            .foregroundStyle(Theme.flash)
                        Text("Create")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.bone)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 88)
                    .background(Theme.slate)
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.controlRadius)
                            .stroke(Theme.line, lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
                }
            }
        }
    }

    private func widgetCard(_ group: GroupWithMembers) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: -8) {
                ForEach(group.members.prefix(3)) { member in
                    AvatarView(profile: member, size: 28)
                        .overlay(Circle().stroke(Theme.slate, lineWidth: 2))
                }
                if group.members.isEmpty {
                    Image(systemName: "person.2")
                        .foregroundStyle(Theme.fog)
                }
            }
            Text(group.group.name)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.bone)
                .lineLimit(1)
            HStack(spacing: 4) {
                Text("\(group.members.count) \(group.members.count == 1 ? "friend" : "friends")")
                    .font(.caption2)
                    .foregroundStyle(Theme.fog)
                if group.streak.currentStreak > 0 {
                    Text("🔥\(group.streak.currentStreak)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.bone)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .frame(height: 88)
        .background(Theme.slate)
        .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
    }

    private var createGroupSheet: some View {
        VStack(spacing: 16) {
            Text("New widget group")
                .font(.headline)
                .foregroundStyle(Theme.bone)
            TextField(
                "",
                text: $newGroupName,
                prompt: Text("Group name").foregroundStyle(Theme.fog)
            )
            .foregroundStyle(Theme.bone)
            .padding(12)
            .background(Theme.carbon)
            .overlay(
                RoundedRectangle(cornerRadius: Theme.controlRadius)
                    .stroke(Theme.line, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))

            Button("Create") {
                Task {
                    await groupsViewModel.createGroup(name: newGroupName)
                    newGroupName = ""
                    showingCreateGroup = false
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .foregroundStyle(Theme.carbon)
            .background(Theme.bone)
            .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
            .disabled(newGroupName.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(20)
        .presentationDetents([.height(220)])
        .background(Theme.slate)
    }

    // MARK: - Shared row/section shells

    private func row<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        HStack {
            content()
                .foregroundStyle(Theme.bone)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(Theme.fog)
        }
        .padding(.horizontal, 14)
        .frame(height: 46)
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

    // MARK: - Account actions

    private func signOut() {
        run {
            try await AccountRepository.shared.signOut(deviceToken: PendingDeviceToken.current)
            OwnPhotoCache.removeAll()
        }
    }

    /// Sign in with Apple accounts confirm with Apple once more first, so
    /// their Apple tokens can be revoked (Guideline 5.1.1(v)); cancelling
    /// that sheet cancels the deletion.
    private func deleteAccount() {
        Task {
            var appleCode: String?
            if AuthService.shared.isSignedInWithApple {
                guard let code = await AppleReauthorizer().authorizationCode() else { return }
                appleCode = code
            }
            run {
                try await AccountRepository.shared.deleteAccount(appleAuthorizationCode: appleCode)
                OwnPhotoCache.removeAll()
            }
        }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        errorMessage = nil
        isWorking = true
        Task {
            do {
                try await work()
                WidgetCenter.shared.reloadAllTimelines()
            } catch {
                errorMessage = error.localizedDescription
            }
            isWorking = false
        }
    }
}

#Preview {
    NavigationStack {
        ProfileView()
    }
}
