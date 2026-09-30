import UIKit
import UserNotifications
import WidgetKit
import InstantsKit

/// Bridges the handful of UIKit app-delegate callbacks SwiftUI's own
/// lifecycle doesn't expose: registering for remote notifications,
/// handling a silent push, and routing a tapped **local** notification
/// (the streak-ending reminder, see `StreakReminderScheduler`) to the
/// right tab. Everything else about this app stays in SwiftUI — this
/// exists only because `@UIApplicationDelegateAdaptor` is still the
/// documented way to receive these callbacks.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        application.registerForRemoteNotifications()
        UNUserNotificationCenter.current().delegate = self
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
                // A friend-request/accepted push means the friend graph
                // changed on ANOTHER device — this device's FriendsView
                // has no local repository call to hang a refresh off of,
                // so bump the signal it observes. See
                // FriendshipChangeSignal's doc comment.
                if let type = userInfo["type"] as? String, type == "friend_request" || type == "friend_accepted" {
                    await FriendshipChangeSignal.shared.bump()
                }
                // Every push has a matching inbox row (migration 00021).
                await InboxBadge.shared.refresh()
                completionHandler(.newData)
            } catch {
                completionHandler(.failed)
            }
        }
    }
}

extension AppDelegate: UNUserNotificationCenterDelegate {
    /// Tapping a notification should land you exactly where you'd act on
    /// it, instead of just foregrounding the app on whatever tab it last
    /// had selected. The two **local** reminders (streak-ending,
    /// instant-expired) are recognized by their fixed identifiers; every
    /// **remote** push type (see `notify-friends`'s dispatch) instead
    /// carries a `type` key in their payload's top-level `userInfo` — a
    /// local notification has no such key, so checking it first and
    /// falling back to the identifier check covers both without either
    /// path shadowing the other.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        if let type = userInfo["type"] as? String {
            switch type {
            case "new_instant":
                // Lands on Social, the same tab the "N friends posted"
                // chip on Capture already jumps to — the Instants grid
                // is where a newly posted photo actually shows up.
                Task { @MainActor in AppTabRouter.shared.selection = .social }
            case "friend_request", "friend_accepted":
                // Both are about the friend graph, not a specific
                // instant — land directly on Social's Friends/Manage
                // segment (not whichever segment Social last showed),
                // where either is actioned or simply confirmed.
                Task { @MainActor in
                    AppTabRouter.shared.pendingSocialSubTab = .friends
                    AppTabRouter.shared.selection = .social
                }
            case "reaction", "reply":
                // Both are listed in the inbox, which opens the instant's
                // activity (seen by, reactions, replies) from there.
                Task { @MainActor in AppTabRouter.shared.showInbox = true }
            case "streak_risk", "streak_broken", "streak_milestone":
                // Streak badges live on the Calendar tab.
                Task { @MainActor in AppTabRouter.shared.selection = .calendar }
            default:
                break
            }
        } else if response.notification.request.identifier == StreakReminderScheduler.identifier
            || response.notification.request.identifier == InstantExpiryReminderScheduler.identifier {
            // Both local reminders are "go post something" nudges.
            Task { @MainActor in
                AppTabRouter.shared.selection = .capture
            }
        }
        completionHandler()
    }

    /// Without this, a local notification is silently swallowed (no
    /// banner/sound) whenever the app happens to already be foregrounded
    /// when it fires — the default is "don't show," not "show."
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        // Alert-only pushes (reaction, reply, friend request) don't reach
        // `didReceiveRemoteNotification`, so update the bell here too.
        Task { @MainActor in await InboxBadge.shared.refresh() }
        completionHandler([.banner, .sound])
    }
}
