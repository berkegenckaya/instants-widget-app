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

    /// Up to `count` members starting at the current one, wrapping — what
    /// the medium widget lays out side by side.
    func window(count: Int) -> [FriendInstant] {
        guard !stack.isEmpty else { return [] }
        return (0..<min(count, stack.count)).map { stack[(currentIndex + $0) % stack.count] }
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
        let groups = AppGroupStore.loadGroups()
        // A widget that was never configured — notably lock-screen
        // widgets, which are added without passing through the group
        // picker — falls back to the default "All Friends" group instead
        // of rendering empty.
        let configured = configuration.group.flatMap { chosen in groups.first { $0.id == chosen.id } }
        guard let group = configured ?? groups.first(where: \.isDefault) else {
            return InstantEntry(date: .now, groupID: nil, stack: [], currentIndex: 0)
        }

        let groupID = group.id
        let stack = WidgetStack.members(of: group)
        let rawIndex = AppGroupStore.stackIndex(forGroupID: groupID)
        let safeIndex = stack.isEmpty ? 0 : rawIndex % stack.count
        return InstantEntry(date: .now, groupID: groupID, stack: stack, currentIndex: safeIndex)
    }
}

/// Stack construction and "which member is shown" rules shared by the
/// timeline provider, the views and the tap intent, so all three agree.
enum WidgetStack {
    /// The group's members in the group's own order (not sync order), so
    /// the stack is stable across reloads. Also re-checks each member's
    /// visibility window at render time (see `expireIfStale`) — the App
    /// Group cache only gets pruned by the *next* sync (push or app
    /// open), so without this a friend's photo would otherwise keep
    /// showing as "current" on the widget indefinitely past its actual
    /// 2h window whenever a sync is missed or delayed.
    static func members(of group: WidgetGroup) -> [FriendInstant] {
        let all = AppGroupStore.loadFriendInstants()
        return group.memberIDs.compactMap { id in all.first { $0.friend.id == id } }.map(expireIfStale)
    }

    /// Clears a cached photo that's aged past
    /// `FriendInstantsSyncService.visibilityWindow` since it was last
    /// synced — a pure, local, no-network check, so this holds even
    /// when the widget hasn't synced in a while (the exact situation a
    /// missed/delayed push leaves it in). Leaves everything else (the
    /// member's identity, so they still render as "waiting for their
    /// first instant" rather than disappearing) untouched.
    private static func expireIfStale(_ item: FriendInstant) -> FriendInstant {
        guard let instant = item.instant,
              item.cachedImageFileName != nil,
              Date().timeIntervalSince(instant.createdAt) >= FriendInstantsSyncService.visibilityWindow
        else { return item }
        var expired = item
        expired.cachedImageFileName = nil
        return expired
    }

    /// First member at or after `start` (wrapping) that has a cached
    /// photo. The lock screen has no room for a "waiting for X"
    /// placeholder, so it skips people who haven't posted.
    static func featuredIndex(in stack: [FriendInstant], from start: Int) -> Int? {
        guard !stack.isEmpty else { return nil }
        for offset in 0..<stack.count {
            let index = (start + offset) % stack.count
            if stack[index].cachedImageFileName != nil { return index }
        }
        return nil
    }

    /// How many members currently have a cached photo — the render-time
    /// signal `InstantWidgetView` uses to decide whether a tap can
    /// advance to someone else (≥2), or should just open the app
    /// instead (fewer than 2 — either the current member is the only
    /// one who's posted, or no one has).
    static func membersWithPhotoCount(_ stack: [FriendInstant]) -> Int {
        stack.filter { $0.cachedImageFileName != nil }.count
    }
}
