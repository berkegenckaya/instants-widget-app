import Foundation
import UserNotifications

/// Warns the signed-in user, via a **local** notification, when a group
/// streak they're part of is about to lapse because they personally
/// haven't posted yet today. Deliberately local rather than server-
/// pushed: real remote push needs the paid Apple Developer Program
/// account (APNs entitlement — see CLAUDE.md "Apple Developer Account
/// Timing"), which doesn't exist yet, but `UNUserNotificationCenter`
/// local notifications need no entitlement or paid account at all, so
/// this works today. The real limitation this implies: it can only warn
/// about *your own* missing post — there's no way to locally notify "Bob
/// hasn't posted yet" the way a server-driven reminder could.
///
/// Lives in InstantsKit (not the app target) and is called from
/// `FriendInstantsSyncService.sync()` rather than only from the Calendar
/// tab's view model — `sync()` runs from several screens (Capture on
/// launch, the Social feed, Widget setup) and is the app's actual "did
/// anything change" heartbeat, so hanging this off just the Calendar
/// tab's `.onAppear` meant it might never fire in a session that never
/// visits Calendar (a real gap caught the same day this was built, not
/// a hypothetical).
public enum StreakReminderScheduler {
    /// Public so `AppDelegate` can recognize a tapped notification as
    /// "one of ours" and route to Capture, without hardcoding the
    /// literal string a second time.
    public static let identifier = "streak-ending-reminder"
    /// How many hours before the streak cron evaluates (00:05 UTC daily,
    /// see migration `00012`) the reminder should fire — late enough to
    /// feel urgent, early enough to still be actionable.
    private static let hoursBeforeUTCRollover = 3

    public static func requestAuthorizationIfNeeded() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    /// Cheap to call on every sync — always starts by clearing whatever
    /// this scheduler previously scheduled, so calling it redundantly
    /// just re-derives the same (or an updated) single pending request
    /// rather than stacking duplicates.
    public static func reschedule(groups: [GroupWithMembers], postedToday: Bool) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])

        // Already posted today — no group can lapse because of *my*
        // inaction, whatever everyone else in it does isn't something
        // this device can warn about.
        guard !postedToday else { return }

        let atRisk = groups.filter { $0.streak.currentStreak > 0 }
        guard !atRisk.isEmpty else { return }

        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        let fireHourUTC = 24 - hoursBeforeUTCRollover
        guard let fireDate = utcCalendar.nextDate(
            after: .now,
            matching: DateComponents(hour: fireHourUTC, minute: 0),
            matchingPolicy: .nextTime
        ) else { return }

        let interval = fireDate.timeIntervalSinceNow
        guard interval > 60 else { return } // don't schedule something effectively already past

        let content = UNMutableNotificationContent()
        if atRisk.count == 1, let name = atRisk.first?.group.name {
            content.title = "Your \(name) streak ends soon"
        } else {
            content.title = "\(atRisk.count) streaks end soon"
        }
        content.body = "You haven't sent an instant today — send one to keep it going 🔥"
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        try? await center.add(request)
    }
}
