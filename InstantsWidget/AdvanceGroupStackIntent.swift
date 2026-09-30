import AppIntents
import WidgetKit
import InstantsKit

/// The interactive widget button behind "tap anywhere on the widget to
/// see the next friend in this group" — a plain `AppIntent`, not a
/// `WidgetConfigurationIntent` (that's for *configuring* a widget
/// instance; this just performs an action on tap). `openAppWhenRun =
/// false` is what keeps the tap from launching the app — the whole
/// point is an in-place update. (When there's genuinely nowhere else to
/// advance to, `InstantWidgetView` renders a `Link` to
/// `WidgetDeepLink.capture` INSTEAD of this intent's `Button` at render
/// time — `openAppWhenRun` has to be a static `Bool`, so that decision
/// can't be made inside `perform()`. See that file's tap-target helpers.)
///
/// State: advances a per-*group* featured friend id in `AppGroupStore`
/// (see its docs for why an id, and why per-group rather than
/// per-widget-instance). WidgetKit
/// automatically reloads the timeline for the widget the button lives
/// in once `perform()` returns — no manual `WidgetCenter` call needed
/// here.
///
/// Always skips members without a cached photo (both the home-screen
/// and lock-screen surfaces used to differ here — home walked a flat
/// index into "waiting for X" placeholders, lock screen searched for a
/// photo — now both land on the next person who's actually posted).
struct AdvanceGroupStackIntent: AppIntent {
    static var title: LocalizedStringResource = "Next Friend"
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Group ID")
    var groupID: String

    init() {}

    init(groupID: UUID) {
        self.groupID = groupID.uuidString
    }

    func perform() async throws -> some IntentResult {
        guard let id = UUID(uuidString: groupID),
              let group = AppGroupStore.loadGroups().first(where: { $0.id == id }) else { return .result() }
        let stack = WidgetStack.members(of: group)
        guard !stack.isEmpty else { return .result() }

        let current = WidgetStack.currentIndex(in: stack, groupID: id)
        let shown = WidgetStack.featuredIndex(in: stack, from: current) ?? current
        let next = WidgetStack.featuredIndex(in: stack, from: shown + 1) ?? shown
        // No OTHER member has a photo — nothing to advance to. In
        // practice this shouldn't be reachable: InstantWidgetView
        // renders a Link (opens the app) instead of this Button-driven
        // intent whenever `WidgetStack.membersWithPhotoCount(stack) < 2`.
        // Guarded here too so a stale timeline snapshot can't still
        // produce a same-index writeback (the exact bug this replaces).
        guard next != shown else { return .result() }
        AppGroupStore.setFeaturedFriendID(stack[next].friend.id, forGroupID: id)

        // A tap-through counts as "seen" (iOS can't report a passive
        // glance): the photo tapped away from and the one now in front.
        // Recorded offline in the App Group; the app uploads it on its
        // next sync — the widget never touches the network.
        AppGroupStore.recordViews([shown, next].compactMap { stack[$0].instant?.id })
        return .result()
    }
}
