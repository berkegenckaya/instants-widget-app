import Foundation
import Supabase
import UserNotifications

/// Sign-out and account deletion (App Review Guideline 5.1.1(v)).
public final class AccountRepository: Sendable {
    public static let shared = AccountRepository()

    private var client: SupabaseClient { SupabaseService.shared.client }
    private static let bucket = "instant-photos"

    private init() {}

    /// Clears what the widget caches on disk so a previous account's
    /// friends never remain on the home screen. Callers reload widget
    /// timelines afterwards.
    public static func clearLocalCaches() {
        AppGroupStore.clearAll()
        ImageCache.removeAll()
        // Streak/expiry reminders are about the account that scheduled
        // them — they used to keep firing after sign-out.
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
        InstantExpiryReminderScheduler.cancelAll()
    }

    /// `deviceToken`: this phone's APNs token, unregistered from the
    /// account *before* the session ends (RLS needs the session to delete
    /// the row). Best-effort — a failure there shouldn't block signing out,
    /// and `register_device_token` also detaches it on the next sign-in.
    public func signOut(deviceToken: String?) async throws {
        if let deviceToken {
            try? await DeviceTokenRepository.shared.unregister(token: deviceToken)
        }
        Self.clearLocalCaches()
        try await AuthService.shared.signOut()
    }

    /// Removes the user's photos from Storage, then deletes the auth user
    /// (which cascades through every table — see migration `00010`).
    /// Storage goes first and aborts on failure so a retry is possible
    /// while the account still exists.
    ///
    /// `appleAuthorizationCode`: a fresh code from re-authenticating with
    /// Apple, for accounts that signed in with Apple. It's handed to the
    /// `revoke-apple-token` Edge Function *first*, while the session is
    /// still valid, so Apple's tokens for this app are revoked (Guideline
    /// 5.1.1(v)). Best-effort: a revocation failure doesn't stop the
    /// user's data from being deleted.
    public func deleteAccount(appleAuthorizationCode: String? = nil) async throws {
        if let appleAuthorizationCode {
            struct Body: Encodable { let authorization_code: String }
            try? await client.functions.invoke(
                "revoke-apple-token",
                options: FunctionInvokeOptions(body: Body(authorization_code: appleAuthorizationCode))
            )
        }
        let instants = try await InstantRepository.shared.fetchMyInstants()
        let paths = instants.map(\.storagePath)
        for chunk in stride(from: 0, to: paths.count, by: 100).map({ Array(paths[$0..<min($0 + 100, paths.count)]) }) {
            _ = try await client.storage.from(Self.bucket).remove(paths: chunk)
        }
        try await client.rpc("delete_my_account").execute()
        Self.clearLocalCaches()
        try? await client.auth.signOut(scope: .local)
    }
}
