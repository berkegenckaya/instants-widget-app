import Foundation
import InstantsKit
import Observation

/// Backs the "Instants" sub-tab in `FriendsView` — the in-app view of
/// friends' current photos that `Features/Feed/` had been a placeholder
/// for since Phase 1. Deliberately thin: `FriendInstantsSyncService.
/// sync()` already does the real work (fetch friends, resolve the
/// newest *visible* instant per friend under the 2h freshness window
/// (`FriendInstantsSyncService.visibilityWindow`), download + cache the
/// photo) for the widget's benefit — this just renders the same result
/// in-app, no separate network/caching path.
@MainActor
@Observable
final class FriendsFeedViewModel {
    private(set) var items: [FriendInstant] = []
    var isLoading = false
    var errorMessage: String?

    func load() async {
        errorMessage = nil
        isLoading = true
        defer { isLoading = false }
        do {
            items = try await FriendInstantsSyncService.shared.sync()
        } catch is CancellationError {
            // Expected, not a real error: happens whenever this load is
            // superseded before it finishes — a pull-to-refresh released
            // by switching tabs, `.task(id: tab)` restarting because the
            // tab changed, or `InstantsChangeSignal` firing a fresh load
            // mid-flight. Showing "CancellationError" to the user would
            // be misleading, so this is a silent no-op.
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
