import AppIntents
import WidgetKit
import InstantsKit

/// The interactive widget button behind "tap anywhere on the widget to
/// see the next friend in this group" — a plain `AppIntent`, not a
/// `WidgetConfigurationIntent` (that's for *configuring* a widget
/// instance; this just performs an action on tap). `openAppWhenRun =
/// false` is what keeps the tap from launching the app — the whole
/// point is an in-place update.
///
/// State: advances a per-*group* index in `AppGroupStore` (see its docs
/// for why per-group rather than per-widget-instance). WidgetKit
/// automatically reloads the timeline for the widget the button lives
/// in once `perform()` returns — no manual `WidgetCenter` call needed
/// here.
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
        guard let id = UUID(uuidString: groupID) else { return .result() }
        let group = AppGroupStore.loadGroups().first { $0.id == id }
        let memberCount = group?.memberIDs.count ?? 0
        guard memberCount > 0 else { return .result() }

        let current = AppGroupStore.stackIndex(forGroupID: id)
        AppGroupStore.setStackIndex((current + 1) % memberCount, forGroupID: id)
        return .result()
    }
}
