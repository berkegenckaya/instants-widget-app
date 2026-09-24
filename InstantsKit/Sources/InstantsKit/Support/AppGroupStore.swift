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

    /// Which member of a group's stack is currently front-facing on the
    /// widget — advanced by `AdvanceGroupStackIntent` on tap. Keyed per
    /// group id (not per widget instance): two widgets configured to the
    /// *same* group will cycle together; two widgets on *different*
    /// groups cycle independently. See CLAUDE.md's Backlog note on why
    /// true per-widget-instance isolation isn't built — not worth the
    /// extra plumbing unless someone actually stacks the same group twice.
    public static func stackIndex(forGroupID groupID: UUID) -> Int {
        defaults?.integer(forKey: stackIndexKeyPrefix + groupID.uuidString) ?? 0
    }

    public static func setStackIndex(_ index: Int, forGroupID groupID: UUID) {
        defaults?.set(index, forKey: stackIndexKeyPrefix + groupID.uuidString)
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
