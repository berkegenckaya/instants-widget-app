import Foundation
import Observation

/// Cross-tab "an instant was posted" signal. `MainTabView`'s tabs each
/// keep their own view alive once visited (standard `TabView` behavior —
/// a tab's `.task` runs once on first visit and does not re-fire on
/// later reselects, since the view is never actually removed from the
/// hierarchy), so posting a new instant from Capture left Profile's
/// "current" card and Friends' "Instants" feed showing stale data until
/// a full app relaunch re-ran `RootView`'s sync. Bumping this after a
/// successful post lets those screens observe the change and refresh
/// themselves without needing a shared data store.
@MainActor
@Observable
public final class InstantsChangeSignal {
    public static let shared = InstantsChangeSignal()

    public private(set) var version = 0

    private init() {}

    public func bump() {
        version += 1
    }
}
