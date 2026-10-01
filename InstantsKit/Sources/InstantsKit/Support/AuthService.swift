import Foundation
import Supabase

/// Wraps Supabase Auth for the app. Two sign-in paths:
///
/// - `signInWithApple(idToken:nonce:)` — the real, production path (Phase 2
///   target). Requires the Sign in with Apple entitlement, which in turn
///   requires a paid Apple Developer account — see CLAUDE.md "Apple
///   Developer Account Timing". Not testable until that account exists.
/// - `signInAsDebugTestUser()` — Supabase anonymous auth, DEBUG-only (see
///   call sites — gated behind `#if DEBUG`). Lets friend-graph/capture/
///   widget work be built and tested on real Supabase data before Sign in
///   with Apple can be exercised end-to-end. Never compiled into Release
///   builds, so it can never ship.
public final class AuthService: Sendable {
    public static let shared = AuthService()

    private var client: SupabaseClient { SupabaseService.shared.client }

    private init() {}

    public var currentUserID: UUID? {
        client.auth.currentSession?.user.id
    }

    /// Whether the current account signed in with Apple (vs. the debug
    /// anonymous path) — decides whether account deletion must revoke
    /// Apple tokens first (Guideline 5.1.1(v)).
    public var isSignedInWithApple: Bool {
        client.auth.currentSession?.user.identities?.contains { $0.provider == "apple" } ?? false
    }

    /// Production sign-in. `idToken` is the identity token from
    /// `ASAuthorizationAppleIDCredential`; `nonce` should be the raw nonce
    /// whose SHA256 hash was sent as the Apple request's nonce (replay
    /// protection) — wired up when the Auth UI is built.
    @discardableResult
    public func signInWithApple(idToken: String, nonce: String?) async throws -> Session {
        try await client.auth.signInWithIdToken(
            credentials: OpenIDConnectCredentials(provider: .apple, idToken: idToken, nonce: nonce)
        )
    }

    /// Dev-only convenience sign-in via Supabase Anonymous Sign-ins.
    /// Requires "Allow anonymous sign-ins" enabled in the Supabase project's
    /// Auth settings. Every call creates a new anonymous auth user — fine
    /// for manual testing, since the resulting profile persists via the
    /// session stored in the Keychain across app launches on that device.
    @discardableResult
    public func signInAsDebugTestUser() async throws -> Session {
        try await client.auth.signInAnonymously()
    }

    public func signOut() async throws {
        try await client.auth.signOut()
    }
}
