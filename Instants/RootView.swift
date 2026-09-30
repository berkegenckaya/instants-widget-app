import SwiftUI
import InstantsKit
import Supabase
import WidgetKit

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
        case ready(Profile)
    }

    /// Local-only (not shared via App Group — purely per-install), so
    /// onboarding is shown exactly once per device regardless of
    /// sign-in state.
    private static let hasSeenOnboardingKey = "hasSeenOnboarding"

    @State private var stage: Stage = .loading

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
                    stage = .ready(profile)
                }
            case .ready:
                MainTabView()
            }
        }
        .task {
            for await (_, session) in SupabaseService.shared.client.auth.authStateChanges {
                await refreshStage(session: session)
            }
        }
    }

    private func refreshStage(session: Session?) async {
        guard session != nil else {
            let hasSeenOnboarding = UserDefaults.standard.bool(forKey: Self.hasSeenOnboardingKey)
            stage = hasSeenOnboarding ? .needsAuth : .onboarding
            return
        }
        do {
            if let profile = try await ProfileRepository.shared.fetchOwnProfile() {
                stage = .ready(profile)
                // Best-effort — a widget lagging behind by one sync cycle
                // is fine (the timeline provider's periodic reload policy
                // is the real safety net); a failure here shouldn't block
                // showing the signed-in home screen.
                Task {
                    _ = try? await FriendInstantsSyncService.shared.sync()
                    WidgetCenter.shared.reloadAllTimelines()
                }
                // Retries registering a device token that arrived at
                // launch, before sign-in completed — see
                // AppDelegate/PendingDeviceToken.
                if let token = PendingDeviceToken.current {
                    Task {
                        try? await DeviceTokenRepository.shared.register(
                            token: token,
                            environment: PendingDeviceToken.environment
                        )
                    }
                }
            } else {
                stage = .needsUsername
            }
        } catch {
            // No profile row yet reads as "not found" via PostgREST, not
            // always a thrown error — but a real fetch failure (e.g.
            // network) also has to land somewhere. Treat it the same as
            // "needs username" so the user isn't stuck on a spinner; the
            // claim step will surface any real error.
            stage = .needsUsername
        }
    }
}

#Preview {
    RootView()
}
