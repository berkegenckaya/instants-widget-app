import Foundation

/// Caches the most recent APNs device token locally (plain
/// `UserDefaults.standard`, not the App Group — this never needs to be
/// read by the widget) so it can be (re-)registered once the user is
/// actually signed in, even if the token arrived at launch before that.
enum PendingDeviceToken {
    private static let tokenKey = "pendingDeviceToken"

    #if DEBUG
    static let environment = "development"
    #else
    static let environment = "production"
    #endif

    static func save(token: String) {
        UserDefaults.standard.set(token, forKey: tokenKey)
    }

    static var current: String? {
        UserDefaults.standard.string(forKey: tokenKey)
    }
}
