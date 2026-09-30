import Foundation
import Observation

/// Cross-tab "a friend request arrived / was accepted remotely" signal —
/// same problem and same fix shape as `InstantsChangeSignal`, just for
/// the friend graph instead of instants. `FriendsView` is a persistent
/// tab root, so its `.task { await viewModel.loadAll() }` only runs once
/// per app session; a friend request another device inserted has no
/// local repository call on THIS device to hang a refresh off of — the
/// only signal this device gets is the push notification itself. Bump
/// this from `AppDelegate.didReceiveRemoteNotification` when that push's
/// payload type is `friend_request`/`friend_accepted`, so `FriendsView`
/// can observe it and refetch. Local mutations (`FriendsViewModel`'s own
/// `sendRequest`/`respond`/`removeFriend`) already update their own
/// `@Observable` state directly and don't need this.
@MainActor
@Observable
public final class FriendshipChangeSignal {
    public static let shared = FriendshipChangeSignal()

    public private(set) var version = 0

    private init() {}

    public func bump() {
        version += 1
    }
}
