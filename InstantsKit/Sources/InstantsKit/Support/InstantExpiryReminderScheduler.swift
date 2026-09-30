import Foundation
import UserNotifications

/// Warns the signed-in user, via a **local** notification, roughly
/// `FriendInstantsSyncService.visibilityWindow` (2h) after their own
/// last post, that it has expired from friends'/widget visibility —
/// nudging them to capture a new one. Local rather than server-pushed
/// for the same reason as `StreakReminderScheduler`: this only needs to
/// warn about the signed-in device's own state, which needs no paid
/// APNs entitlement to do locally.
///
/// Scheduled directly from `InstantRepository.postInstant()` at post
/// time (see that method), not recomputed from fetched data on every
/// load — posting is the one moment "when did my current instant start
/// expiring" is known precisely and cheaply, and nothing external can
/// change your own most recent post's timestamp after the fact.
public enum InstantExpiryReminderScheduler {
    /// Public so `AppDelegate` can recognize a tapped notification as
    /// "one of ours" and route to Capture, without hardcoding the
    /// literal string a second time.
    public static let identifier = "instant-expiry-reminder"

    public static func requestAuthorizationIfNeeded() async {
        // Identical body to StreakReminderScheduler's — kept as a
        // separate copy rather than a shared helper, matching this
        // codebase's existing preference for small, independent
        // scheduler types over a shared notification-scheduling base.
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    /// Always clears any previously scheduled reminder first — same
    /// safety pattern as `StreakReminderScheduler.reschedule`, so
    /// posting a second instant within the visibility window replaces
    /// rather than stacks the pending reminder.
    public static func reschedule(postedAt: Date) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])

        let fireDate = postedAt.addingTimeInterval(FriendInstantsSyncService.visibilityWindow)
        let interval = fireDate.timeIntervalSinceNow
        guard interval > 60 else { return } // don't schedule something effectively already past

        let content = UNMutableNotificationContent()
        content.title = "Your Instant just expired"
        content.body = "Capture a new one so your friends can still see you"
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        try? await center.add(request)
    }
}
