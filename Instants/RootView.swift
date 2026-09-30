import SwiftUI
import InstantsKit
import Supabase

/// Routes between sign-in, username setup, and the signed-in app based on
/// Supabase's auth state. Listens to `authStateChanges` (rather than
/// checking once) so it reacts correctly to both sign-in and sign-out,
/// and to session restoration from the Keychain on cold launch.
struct RootView: View {
    private enum Stage {
        case loading
        case onboarding
        case needsAuth
        case needsUsername
        /// Signed in, but the profile couldn't be fetched (offline, server
        /// error). Distinct from `.needsUsername` on purpose — see
        /// `refreshStage`.
        case failed
        case ready(Profile)
    }

    /// Local-only (not shared via App Group — purely per-install), so
    /// onboarding is shown exactly once per device regardless of
    /// sign-in state.
    private static let hasSeenOnboardingKey = "hasSeenOnboarding"

    @State private var stage: Stage = .loading

    private var isReady: Bool {
        if case .ready = stage { return true }
        return false
    }

    var body: some View {
        Group {
            switch stage {
            case .loading:
                ZStack {
                    Theme.carbon.ignoresSafeArea()
                    ProgressView().tint(Theme.bone)
                }
            case .onboarding:
                OnboardingView {
                    UserDefaults.standard.set(true, forKey: Self.hasSeenOnboardingKey)
                    stage = .needsAuth
                }
            case .needsAuth:
                AuthView()
            case .needsUsername:
                UsernameSetupView { profile in
                    becomeReady(with: profile)
                }
            case .failed:
                failedView
            case .ready:
                MainTabView()
            }
        }
        .task {
            for await (event, session) in SupabaseService.shared.client.auth.authStateChanges {
                // Token refreshes (hourly) and profile metadata updates
                // don't change who is signed in — re-running the whole
                // routing on them used to bounce a signed-in user to the
                // username screen whenever the profile fetch hit a network
                // blip, and fired a full sync every hour.
                if (event == .tokenRefreshed || event == .userUpdated), isReady { continue }
                await refreshStage(session: session)
            }
        }
    }

    private var failedView: some View {
        VStack(spacing: 16) {
            Image(systemName: "wifi.exclamationmark")
                .font(.largeTitle)
                .foregroundStyle(Theme.fog)
            Text("Couldn't reach Instants.\nCheck your connection and try again.")
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.fog)
            Button("Try again") {
                stage = .loading
                Task { await refreshStage(session: SupabaseService.shared.client.auth.currentSession) }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.bone)
            .padding(.horizontal, 24)
            .frame(height: 44)
            .background(Theme.slate)
            .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.carbon)
    }

    private func refreshStage(session: Session?) async {
        guard session != nil else {
            let hasSeenOnboarding = UserDefaults.standard.bool(forKey: Self.hasSeenOnboardingKey)
            stage = hasSeenOnboarding ? .needsAuth : .onboarding
            return
        }
        do {
            if let profile = try await ProfileRepository.shared.fetchOwnProfile() {
                becomeReady(with: profile)
            } else {
                // Genuinely no profile row yet — `fetchOwnProfile` returns
                // nil only for that case now, never for a failed request.
                stage = .needsUsername
            }
        } catch {
            // A failed fetch is NOT "needs username" (that used to send
            // existing users to the claim screen, where saving then failed
            // as "username taken"). Stay in the app if already in it;
            // otherwise offer a retry.
            if !isReady { stage = .failed }
        }
    }

    /// Everything that should happen once the user is fully signed in
    /// with a profile — shared by the launch path and by finishing
    /// username setup. The username-setup path used to skip this, so a
    /// brand-new user's device token wasn't registered (no pushes) and
    /// the widget cache wasn't filled until their next app launch.
    private func becomeReady(with profile: Profile) {
        stage = .ready(profile)
        // Best-effort — a widget lagging behind by one sync cycle is fine
        // (the timeline provider's periodic reload policy is the real
        // safety net); a failure here shouldn't block the home screen.
        // `sync()` reloads widget timelines itself.
        FriendInstantsSyncService.shared.syncInBackground()
        // Retries registering a device token that arrived at launch,
        // before sign-in completed — see AppDelegate/PendingDeviceToken.
        if let token = PendingDeviceToken.current {
            Task {
                try? await DeviceTokenRepository.shared.register(
                    token: token,
                    environment: PendingDeviceToken.environment
                )
            }
        }
    }
}

#Preview {
    RootView()
}
