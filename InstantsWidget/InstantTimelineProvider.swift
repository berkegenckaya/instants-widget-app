import WidgetKit
import InstantsKit

/// One timeline entry: the chosen friend's latest cached instant (or none
/// yet). Rendering reads only the App Group cache — never the network —
/// per the plan's "Update Flow": the app/push handler is what keeps that
/// cache fresh, the widget just renders it.
struct InstantEntry: TimelineEntry {
    let date: Date
    let friendInstant: FriendInstant?
}

struct InstantTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> InstantEntry {
        InstantEntry(date: .now, friendInstant: nil)
    }

    func snapshot(for configuration: FriendPickerIntent, in context: Context) async -> InstantEntry {
        entry(for: configuration)
    }

    func timeline(for configuration: FriendPickerIntent, in context: Context) async -> Timeline<InstantEntry> {
        let entry = entry(for: configuration)
        // Fallback refresh policy per the plan: push-driven reloads keep
        // this fresh in seconds/minutes; this periodic reload is the safety
        // net if a push is missed. Tuned later against real usage/battery
        // data — 30 minutes is a reasonable starting point.
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 30, to: .now) ?? .now
        return Timeline(entries: [entry], policy: .after(nextRefresh))
    }

    private func entry(for configuration: FriendPickerIntent) -> InstantEntry {
        guard let friendID = configuration.friend?.id else {
            return InstantEntry(date: .now, friendInstant: nil)
        }
        let match = AppGroupStore.loadFriendInstants().first { $0.friend.id == friendID }
        return InstantEntry(date: .now, friendInstant: match)
    }
}
