import Foundation
import Supabase

/// Registers this device's APNs token so `notify-friends` (the Edge
/// Function) knows where to send a silent push when a friend posts.
/// Requires the `aps-environment` entitlement, which requires the paid
/// Apple Developer Program — see CLAUDE.md "Apple Developer Account
/// Timing". Calling `register` without it simply never gets a token to
/// register in the first place (`registerForRemoteNotifications()` fails
/// silently at the OS level); this repository doesn't need to know that,
/// it just upserts whatever token it's given.
public final class DeviceTokenRepository: Sendable {
    public static let shared = DeviceTokenRepository()

    private var client: SupabaseClient { SupabaseService.shared.client }

    private init() {}

    private struct TokenPayload: Encodable {
        let user_id: UUID
        let token: String
        let environment: String
        let updated_at: Date
    }

    /// `environment` is "development" for Debug builds (Xcode/TestFlight
    /// via Xcode) and "production" for App Store builds — see
    /// `#if DEBUG` at the call site in the app target.
    ///
    /// Goes through the `register_device_token` RPC (migration `00018`),
    /// which also detaches this token from any *other* account — a phone
    /// belongs to whoever is signed in on it now. Falls back to the plain
    /// upsert if that migration hasn't been applied yet.
    public func register(token: String, environment: String) async throws {
        guard let me = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }
        struct Params: Encodable { let p_token: String; let p_environment: String }
        do {
            try await client.rpc("register_device_token", params: Params(p_token: token, p_environment: environment)).execute()
            return
        } catch is PostgrestError {
            // RPC missing (00018 not pushed yet) — fall through.
        }
        _ = try await client
            .from("device_tokens")
            .upsert(
                TokenPayload(user_id: me, token: token, environment: environment, updated_at: .now),
                onConflict: "user_id,token"
            )
            .execute()
    }

    /// Stops pushes for the signed-in account on this device — called
    /// before signing out, while the session (and so RLS access to the
    /// row) still exists. Without it the phone kept receiving the
    /// previous account's notifications after sign-out.
    public func unregister(token: String) async throws {
        guard let me = AuthService.shared.currentUserID else { return }
        _ = try await client
            .from("device_tokens")
            .delete()
            .eq("user_id", value: me)
            .eq("token", value: token)
            .execute()
    }
}
