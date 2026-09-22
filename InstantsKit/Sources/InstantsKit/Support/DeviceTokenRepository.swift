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
    public func register(token: String, environment: String) async throws {
        guard let me = AuthService.shared.currentUserID else {
            throw ProfileRepositoryError.notSignedIn
        }
        _ = try await client
            .from("device_tokens")
            .upsert(
                TokenPayload(user_id: me, token: token, environment: environment, updated_at: .now),
                onConflict: "user_id,token"
            )
            .execute()
    }
}
