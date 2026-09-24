import AppIntents
import InstantsKit

/// The entity a user picks between when configuring a widget instance —
/// now a *group* rather than a single friend, so the widget can show a
/// stack of members cycling on tap. Backed by whatever is currently in
/// the App Group cache (populated by the app — see
/// `AppGroupStore.saveGroups`) rather than a live network call, since
/// widget configuration UI has the same tight execution budget as the
/// widget itself.
struct GroupEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Group"
    static var defaultQuery = GroupEntityQuery()

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct GroupEntityQuery: EntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [GroupEntity] {
        AppGroupStore.loadGroups()
            .filter { identifiers.contains($0.id) }
            .map { GroupEntity(id: $0.id, name: $0.name) }
    }

    func suggestedEntities() async throws -> [GroupEntity] {
        AppGroupStore.loadGroups()
            .map { GroupEntity(id: $0.id, name: $0.name) }
    }

    /// Called by WidgetKit to pre-fill the configuration parameter
    /// *before* the user has ever opened "Edit Widget" — this is what
    /// makes a freshly-added widget show every friend immediately
    /// instead of the empty "long-press to choose a group" state.
    /// Confirmed explicitly with the user this is the wanted default.
    func defaultResult() async -> GroupEntity? {
        guard let defaultGroup = AppGroupStore.loadGroups().first(where: \.isDefault) else { return nil }
        return GroupEntity(id: defaultGroup.id, name: defaultGroup.name)
    }
}

/// Per-widget-instance configuration: which group this particular widget
/// on the home screen shows. Users set this by long-pressing the widget
/// and choosing "Edit Widget" — though a fresh add already defaults to
/// the "All Friends" group via `GroupEntityQuery.defaultResult()`.
struct GroupPickerIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Choose Group"
    static var description = IntentDescription("Choose which group's instants this widget shows.")

    @Parameter(title: "Group")
    var group: GroupEntity?
}
