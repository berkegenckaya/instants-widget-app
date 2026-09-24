import WidgetKit
import InstantsKit

/// One timeline entry: the configured group's member stack, plus which
/// member is currently front-facing. Rendering reads only the App Group
/// cache — never the network — per CLAUDE.md's "Update Flow": the
/// app/push handler is what keeps that cache fresh, the widget just
/// renders it.
struct InstantEntry: TimelineEntry {
    let date: Date
    let groupID: UUID?
    let stack: [FriendInstant]
    let currentIndex: Int

    var current: FriendInstant? {
        stack.indices.contains(currentIndex) ? stack[currentIndex] : nil
    }
}

struct InstantTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> InstantEntry {
        InstantEntry(date: .now, groupID: nil, stack: [], currentIndex: 0)
    }

    func snapshot(for configuration: GroupPickerIntent, in context: Context) async -> InstantEntry {
        entry(for: configuration)
    }

    func timeline(for configuration: GroupPickerIntent, in context: Context) async -> Timeline<InstantEntry> {
        let entry = entry(for: configuration)
        // Fallback refresh policy: push-driven reloads (Phase 6) keep
        // this fresh in seconds/minutes once the paid account exists;
        // this periodic reload is the safety net if a push is missed.
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 30, to: .now) ?? .now
        return Timeline(entries: [entry], policy: .after(nextRefresh))
    }

    private func entry(for configuration: GroupPickerIntent) -> InstantEntry {
        guard let groupID = configuration.group?.id,
              let group = AppGroupStore.loadGroups().first(where: { $0.id == groupID }) else {
            return InstantEntry(date: .now, groupID: nil, stack: [], currentIndex: 0)
        }

        let allFriendInstants = AppGroupStore.loadFriendInstants()
        // Preserve the group's own member order (not loadFriendInstants'
        // order) so the stack is stable across reloads regardless of
        // sync timing.
        let stack = group.memberIDs.compactMap { memberID in
            allFriendInstants.first { $0.friend.id == memberID }
        }

        let rawIndex = AppGroupStore.stackIndex(forGroupID: groupID)
        let safeIndex = stack.isEmpty ? 0 : rawIndex % stack.count
        return InstantEntry(date: .now, groupID: groupID, stack: stack, currentIndex: safeIndex)
    }
}
