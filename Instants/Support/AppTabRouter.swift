import Foundation
import Observation

/// The app's three main tabs. Profile isn't one of these — it's a sheet
/// reached from a corner button on every tab's toolbar (see
/// `ProfileCornerButton`), matching Locket's corner avatar button rather
/// than a dedicated tab.
enum AppTab: Hashable {
    case calendar, capture, social
}

/// A sub-segment inside `FriendsView` (the Social tab's screen) that a
/// notification tap can request directly — e.g. a friend-request push
/// should land on Requests, not whichever segment Social happened to
/// last show. Consumed once by `FriendsView` and cleared, same
/// "arrived early, read later" shape as `PendingDeviceToken` elsewhere
/// in this codebase, just in-memory since it only needs to survive one
/// notification tap.
enum SocialSubTab: Equatable {
    case friends
}

/// Shared across `MainTabView`'s `TabView` selection so screens that
/// aren't the tab bar itself can still switch tabs programmatically —
/// e.g. `CaptureView`'s "friends posted" chip jumping to Social, or a
/// tapped streak-reminder notification jumping to Capture (see
/// `AppDelegate`). A real singleton (`.shared`), not just an
/// `.environment`-injected instance, specifically so `AppDelegate` —
/// which lives outside the SwiftUI view hierarchy entirely and has no
/// way to read a `@State`-owned instance — can still reach it. Injected
/// into the view hierarchy via `.environment(AppTabRouter.shared)` from
/// `MainTabView`.
@MainActor
@Observable
final class AppTabRouter {
    static let shared = AppTabRouter()

    var selection: AppTab = .capture

    /// Set alongside `selection = .social` by a friend-request/accepted
    /// notification tap; `FriendsView` reads it once to pick its own
    /// internal sub-segment, then clears it back to `nil`.
    var pendingSocialSubTab: SocialSubTab?

    /// Presents the notification inbox (bell button, or a tapped
    /// reaction/reply push). Owned here, not by each tab, so there's one
    /// inbox sheet for the whole app.
    var showInbox = false

    private init() {}
}
