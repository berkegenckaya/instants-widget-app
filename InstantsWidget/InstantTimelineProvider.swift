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

    /// Indices of members who currently have a photo, in stack order.
    /// The home and lock-screen widgets only ever *show* these — a friend
    /// who hasn't posted (or whose photo expired) is skipped entirely
    /// rather than rendered as a "waiting for X" tile. `stack` keeps the
    /// full member list so a featured friend whose photo just expired
    /// still has a position to continue from (see `currentIndex`).
    var photoIndices: [Int] {
        stack.indices.filter { stack[$0].cachedImageFileName != nil }
    }

    /// The member actually shown: the first one with a photo at or after
    /// `currentIndex`, wrapping. Nil when nobody in the group has one.
    var featuredIndex: Int? {
        WidgetStack.featuredIndex(in: stack, from: currentIndex)
    }

    var featured: FriendInstant? {
        featuredIndex.map { stack[$0] }
    }

    /// Up to `count` members *with a photo*, starting at the featured one
    /// and wrapping — what the medium widget lays out side by side.
    func photoWindow(count: Int) -> [FriendInstant] {
        let indices = photoIndices
        guard let featuredIndex, let start = indices.firstIndex(of: featuredIndex) else { return [] }
        return (0..<min(count, indices.count)).map { stack[indices[(start + $0) % indices.count]] }
    }
}

struct InstantTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> InstantEntry {
        InstantEntry(date: .now, groupID: nil, stack: [], currentIndex: 0)
    }

    func snapshot(for configuration: GroupPickerIntent, in context: Context) async -> InstantEntry {
        entry(for: configuration, at: .now)
    }

    func timeline(for configuration: GroupPickerIntent, in context: Context) async -> Timeline<InstantEntry> {
        let now = Date.now
        // Fallback refresh policy: push-driven reloads (Phase 6) keep
        // this fresh in seconds/minutes once the paid account exists;
        // this periodic reload is the safety net if a push is missed.
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 30, to: now) ?? now
        // One extra entry at each moment a shown photo ages past the
        // visibility window before that refresh — `expireIfStale` only
        // runs when an entry is built, so with a single entry an expired
        // photo could stay up for up to 30 more minutes.
        let expiries = expiryDates(for: configuration, after: now, before: nextRefresh)
        let entries = [entry(for: configuration, at: now)] + expiries.map { entry(for: configuration, at: $0) }
        return Timeline(entries: entries, policy: .after(nextRefresh))
    }

    private func configuredGroup(for configuration: GroupPickerIntent) -> WidgetGroup? {
        let groups = AppGroupStore.loadGroups()
        // A widget that was never configured — notably lock-screen
        // widgets, which are added without passing through the group
        // picker — falls back to the default "All Friends" group instead
        // of rendering empty.
        let configured = configuration.group.flatMap { chosen in groups.first { $0.id == chosen.id } }
        return configured ?? groups.first(where: \.isDefault)
    }

    private func entry(for configuration: GroupPickerIntent, at date: Date) -> InstantEntry {
        guard let group = configuredGroup(for: configuration) else {
            return InstantEntry(date: date, groupID: nil, stack: [], currentIndex: 0)
        }

        let groupID = group.id
        let stack = WidgetStack.members(of: group, at: date)
        return InstantEntry(date: date, groupID: groupID, stack: stack, currentIndex: WidgetStack.currentIndex(in: stack, groupID: groupID))
    }

    /// When each cached photo in the configured group expires, limited to
    /// the window before the next scheduled refresh (+1s so the entry is
    /// built just *after* the cutoff, where `expireIfStale` sees it).
    private func expiryDates(for configuration: GroupPickerIntent, after start: Date, before end: Date) -> [Date] {
        guard let group = configuredGroup(for: configuration) else { return [] }
        let dates = WidgetStack.members(of: group, at: start).compactMap { item -> Date? in
            guard item.cachedImageFileName != nil, let created = item.instant?.createdAt else { return nil }
            return created.addingTimeInterval(FriendInstantsSyncService.visibilityWindow + 1)
        }
        return Array(Set(dates.filter { $0 > start && $0 < end })).sorted()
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
    static func members(of group: WidgetGroup, at date: Date = .now) -> [FriendInstant] {
        let all = AppGroupStore.loadFriendInstants()
        return group.memberIDs.compactMap { id in all.first { $0.friend.id == id } }.map { expireIfStale($0, at: date) }
    }

    /// Clears a cached photo that's aged past
    /// `FriendInstantsSyncService.visibilityWindow` since it was last
    /// synced — a pure, local, no-network check, so this holds even
    /// when the widget hasn't synced in a while (the exact situation a
    /// missed/delayed push leaves it in). The member stays in the stack
    /// (indices must stay stable, see `InstantEntry.photoIndices`) but
    /// is skipped when rendering, like anyone who hasn't posted.
    private static func expireIfStale(_ item: FriendInstant, at date: Date) -> FriendInstant {
        guard let instant = item.instant,
              item.cachedImageFileName != nil,
              date.timeIntervalSince(instant.createdAt) >= FriendInstantsSyncService.visibilityWindow
        else { return item }
        var expired = item
        expired.cachedImageFileName = nil
        return expired
    }

    /// Position of the group's featured friend (stored by id — see
    /// `AppGroupStore.featuredFriendID`) in `stack`; 0 when none is stored
    /// or they're no longer in it.
    static func currentIndex(in stack: [FriendInstant], groupID: UUID) -> Int {
        guard let featuredID = AppGroupStore.featuredFriendID(forGroupID: groupID) else { return 0 }
        return stack.firstIndex { $0.friend.id == featuredID } ?? 0
    }

    /// First member at or after `start` (wrapping) that has a cached
    /// photo. Every widget surface (home and lock screen) shows only
    /// members with a photo, so this picks who's actually displayed.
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
