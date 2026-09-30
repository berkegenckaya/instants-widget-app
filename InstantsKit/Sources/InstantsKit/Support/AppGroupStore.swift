import Foundation

/// Reads/writes the data the widget extension needs but cannot fetch itself
/// on every timeline reload (session info, the list of friends' latest
/// instants). The app writes here after syncing with Supabase or handling a
/// push; the widget's timeline provider only reads. See the plan's "Update
/// Flow" section for the full round trip.
public enum AppGroupStore {
    // Computed rather than a stored `static let` so it isn't flagged as
    // shared mutable global state under Swift 6 strict concurrency —
    // `UserDefaults(suiteName:)` is cheap to look up on each call.
    private static var defaults: UserDefaults? {
        UserDefaults(suiteName: AppConfig.appGroupIdentifier)
    }
    private static let friendInstantsKey = "friendInstants"
    private static let groupsKey = "widgetGroups"
    private static let stackIndexKeyPrefix = "groupStackIndex."
    private static let featuredKeyPrefix = "groupFeaturedFriend."
    private static let seenKey = "seenInstantIDs"
    private static let pendingViewsKey = "pendingViewIDs"
    private static let maxSeenRemembered = 500

    /// Shared container directory both the app and widget extension can
    /// write/read files in (used by `ImageCache` for cached photos).
    public static var containerURL: URL {
        guard let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppConfig.appGroupIdentifier) else {
            fatalError("App Group '\(AppConfig.appGroupIdentifier)' is not configured for this target — check the App Groups capability in project.yml.")
        }
        return url
    }

    /// The latest known snapshot of each friend's instant, as last written
    /// by the app. This is what the widget timeline provider reads.
    public static func loadFriendInstants() -> [FriendInstant] {
        guard let data = defaults?.data(forKey: friendInstantsKey) else { return [] }
        return (try? JSONDecoder.instantsDecoder.decode([FriendInstant].self, from: data)) ?? []
    }

    /// Called by the app after a sync or a push-triggered refresh, before
    /// asking WidgetKit to reload timelines.
    public static func saveFriendInstants(_ items: [FriendInstant]) {
        guard let data = try? JSONEncoder.instantsEncoder.encode(items) else { return }
        defaults?.set(data, forKey: friendInstantsKey)
    }

    /// The signed-in user's groups (id, name, member ids) — what the
    /// widget's `GroupEntityQuery` lists as configuration choices, and
    /// what `InstantTimelineProvider` resolves a group's member stack
    /// from (by matching `memberIDs` against `loadFriendInstants()`).
    public static func loadGroups() -> [WidgetGroup] {
        guard let data = defaults?.data(forKey: groupsKey) else { return [] }
        return (try? JSONDecoder.instantsDecoder.decode([WidgetGroup].self, from: data)) ?? []
    }

    public static func saveGroups(_ groups: [WidgetGroup]) {
        guard let data = try? JSONEncoder.instantsEncoder.encode(groups) else { return }
        defaults?.set(data, forKey: groupsKey)
    }

    /// Instants this device has opened (in-app) or tapped through (on the
    /// widget) — drives the feed's "new" dot. Shared with the widget
    /// extension, which records taps without any network access.
    public static func seenInstantIDs() -> Set<UUID> {
        Set((defaults?.stringArray(forKey: seenKey) ?? []).compactMap(UUID.init(uuidString:)))
    }

    /// Records views locally (for the dot) and queues them for upload —
    /// the app flushes the queue to the server on its next sync.
    public static func recordViews(_ ids: [UUID]) {
        guard !ids.isEmpty else { return }
        var seen = defaults?.stringArray(forKey: seenKey) ?? []
        var pending = defaults?.stringArray(forKey: pendingViewsKey) ?? []
        for id in ids.map(\.uuidString) {
            if !seen.contains(id) { seen.append(id) }
            if !pending.contains(id) { pending.append(id) }
        }
        defaults?.set(Array(seen.suffix(maxSeenRemembered)), forKey: seenKey)
        defaults?.set(pending, forKey: pendingViewsKey)
    }

    /// Returns and clears the upload queue.
    public static func takePendingViews() -> [UUID] {
        let pending = (defaults?.stringArray(forKey: pendingViewsKey) ?? []).compactMap(UUID.init(uuidString:))
        defaults?.removeObject(forKey: pendingViewsKey)
        return pending
    }

    public static func requeuePendingViews(_ ids: [UUID]) {
        guard !ids.isEmpty else { return }
        var pending = defaults?.stringArray(forKey: pendingViewsKey) ?? []
        for id in ids.map(\.uuidString) where !pending.contains(id) { pending.append(id) }
        defaults?.set(pending, forKey: pendingViewsKey)
    }

    /// Wipes everything the widget could show — called on sign-out and
    /// account deletion so a previous user's friends never linger on the
    /// home screen.
    public static func clearAll() {
        defaults?.removeObject(forKey: friendInstantsKey)
        defaults?.removeObject(forKey: groupsKey)
        defaults?.removeObject(forKey: seenKey)
        defaults?.removeObject(forKey: pendingViewsKey)
        for key in defaults?.dictionaryRepresentation().keys ?? [:].keys
        where key.hasPrefix(stackIndexKeyPrefix) || key.hasPrefix(featuredKeyPrefix) {
            defaults?.removeObject(forKey: key)
        }
    }

    /// Which member of a group's stack is currently front-facing on the
    /// widget — advanced by `AdvanceGroupStackIntent` on tap, and pointed
    /// at a friend's brand-new post by `FriendInstantsSyncService`. Keyed
    /// per group id (not per widget instance): two widgets configured to
    /// the *same* group cycle together; see CLAUDE.md's Backlog note.
    ///
    /// Stored as the friend's **id**, not a position (it was a position
    /// until 2026-09-30): positions shifted whenever a member was removed
    /// from the group, and the sync and the widget counted positions over
    /// different lists (the widget drops members who aren't friends), so
    /// the widget could jump to — or feature — the wrong person.
    public static func featuredFriendID(forGroupID groupID: UUID) -> UUID? {
        defaults?.string(forKey: featuredKeyPrefix + groupID.uuidString).flatMap(UUID.init(uuidString:))
    }

    public static func setFeaturedFriendID(_ friendID: UUID, forGroupID groupID: UUID) {
        defaults?.set(friendID.uuidString, forKey: featuredKeyPrefix + groupID.uuidString)
    }
}

extension JSONDecoder {
    static let instantsDecoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}

extension JSONEncoder {
    static let instantsEncoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()
}
