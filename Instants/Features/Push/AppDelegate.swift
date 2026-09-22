import UIKit
import WidgetKit
import InstantsKit

/// Bridges the handful of UIKit app-delegate callbacks SwiftUI's own
/// lifecycle doesn't expose: registering for remote notifications and
/// handling a silent push. Everything else about this app stays in
/// SwiftUI — this exists only because `@UIApplicationDelegateAdaptor` is
/// still the documented way to receive these two callbacks.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        application.registerForRemoteNotifications()
        return true
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        let token = deviceToken.map { String(format: "%02x", $0) }.joined()
        PendingDeviceToken.save(token: token)
        Task {
            // The token can arrive before sign-in completes (registration
            // happens at launch, before RootView resolves auth state) —
            // if so this silently no-ops via ProfileRepositoryError, and
            // RootView retries it once the session is ready. See
            // PendingDeviceToken.
            try? await DeviceTokenRepository.shared.register(token: token, environment: PendingDeviceToken.environment)
        }
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        // Expected to fail until the paid Apple Developer Program exists
        // and `aps-environment` is back in Instants.entitlements — see
        // CLAUDE.md "Apple Developer Account Timing". Not logged as an
        // error condition for that reason; this is the normal state today.
    }

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        Task {
            do {
                _ = try await FriendInstantsSyncService.shared.sync()
                WidgetCenter.shared.reloadAllTimelines()
                completionHandler(.newData)
            } catch {
                completionHandler(.failed)
            }
        }
    }
}
