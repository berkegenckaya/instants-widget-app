import AppIntents
import InstantsKit

/// The entity a user picks between when configuring a widget instance
/// ("show me this friend"). Backed by whatever is currently in the App
/// Group cache (populated by the app — see AppGroupStore) rather than a
/// live network call, since widget configuration UI has the same tight
/// execution budget as the widget itself.
struct FriendEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Friend"
    static var defaultQuery = FriendEntityQuery()

    let id: UUID
    let username: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(username)")
    }
}

struct FriendEntityQuery: EntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [FriendEntity] {
        AppGroupStore.loadFriendInstants()
            .filter { identifiers.contains($0.friend.id) }
            .map { FriendEntity(id: $0.friend.id, username: $0.friend.username) }
    }

    func suggestedEntities() async throws -> [FriendEntity] {
        AppGroupStore.loadFriendInstants()
            .map { FriendEntity(id: $0.friend.id, username: $0.friend.username) }
    }
}

/// Per-widget-instance configuration: which friend this particular widget
/// on the home screen displays. Users set this by long-pressing the widget
/// and choosing "Edit Widget" once it's added.
struct FriendPickerIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Choose Friend"
    static var description = IntentDescription("Choose which friend's instant this widget shows.")

    @Parameter(title: "Friend")
    var friend: FriendEntity?
}
