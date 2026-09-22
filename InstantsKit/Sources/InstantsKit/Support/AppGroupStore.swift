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
