import SwiftUI
import InstantsKit

/// The in-app notification inbox: everything that also sends a push
/// (friend requests/accepts, new instants, reactions, replies), kept so
/// nothing is lost when a push is missed or swiped away. Opening it marks
/// everything read; rows that were unread stay highlighted for this visit.
struct InboxView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppTabRouter.self) private var router

    @State private var items: [AppNotification] = []
    @State private var unreadIDs: Set<UUID> = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var activityInstant: Instant?

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 8) {
                    if items.isEmpty {
                        emptyState
                    }
                    ForEach(items) { item in
                        Button { open(item) } label: { row(item) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(20)
            }
            .background(Theme.carbon)
            .navigationTitle("Notifications")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(Theme.bone)
                }
            }
            .refreshable { await load() }
            .task { await load() }
            .sheet(item: $activityInstant) { instant in
                InstantActivitySheet(instant: instant)
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        VStack(spacing: 8) {
            if isLoading {
                ProgressView().tint(Theme.bone)
            } else if let errorMessage {
                Text(errorMessage)
            } else {
                Image(systemName: "bell")
                    .font(.largeTitle)
                Text("No notifications yet")
                    .font(.headline)
                    .foregroundStyle(Theme.bone)
                Text("Friend requests, reactions and replies show up here.")
                    .font(.subheadline)
            }
        }
        .foregroundStyle(Theme.fog)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
    }

    private func row(_ item: AppNotification) -> some View {
        let isUnread = unreadIDs.contains(item.id)
        return HStack(alignment: .top, spacing: 12) {
            if let actor = item.actor {
                AvatarView(profile: actor, size: 38)
            } else {
                InitialsAvatar(username: "?", size: 38)
            }
            VStack(alignment: .leading, spacing: 3) {
                message(for: item)
                    .font(.subheadline)
                    .foregroundStyle(Theme.bone)
                    .multilineTextAlignment(.leading)
                Text(item.createdAt.formatted(.relative(presentation: .named)))
                    .font(.caption)
                    .foregroundStyle(Theme.fog)
            }
            Spacer(minLength: 0)
            if isUnread {
                Circle()
                    .fill(Theme.flash)
                    .frame(width: 8, height: 8)
                    .padding(.top, 6)
                    .accessibilityLabel("Unread")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isUnread ? Theme.slate : Theme.slate.opacity(0.4))
        .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
    }

    private func message(for item: AppNotification) -> Text {
        let name = Text(item.actor.map { $0.displayName ?? $0.username } ?? "Someone").bold()
        switch item.kind {
        case .newInstant:
            if let caption = item.body, !caption.isEmpty {
                return Text("\(name) posted an Instant: “\(caption)”")
            }
            return Text("\(name) posted an Instant")
        case .friendRequest:
            return Text("\(name) sent you a friend request")
        case .friendAccepted:
            return Text("\(name) accepted your friend request")
        case .reaction:
            return Text("\(name) reacted \(item.body ?? "") to your Instant")
        case .reply:
            return Text("\(name) replied: \(item.body ?? "")")
        case nil:
            return Text(item.body ?? "")
        }
    }

    /// Same destinations as tapping the matching push (see AppDelegate).
    private func open(_ item: AppNotification) {
        switch item.kind {
        case .newInstant:
            router.selection = .social
            dismiss()
        case .friendRequest, .friendAccepted:
            router.pendingSocialSubTab = .friends
            router.selection = .social
            dismiss()
        case .reaction, .reply:
            guard let instantID = item.instantID else { return }
            Task {
                activityInstant = try? await InstantRepository.shared.fetchInstant(id: instantID)
            }
        case nil:
            break
        }
    }

    private func load() async {
        errorMessage = nil
        do {
            let fetched = try await NotificationRepository.shared.fetchRecent()
            items = fetched
            unreadIDs.formUnion(fetched.filter(\.isUnread).map(\.id))
            if fetched.contains(where: \.isUnread) {
                try? await NotificationRepository.shared.markAllRead()
            }
            InboxBadge.shared.clear()
        } catch is CancellationError {
        } catch {
            errorMessage = "Couldn't load notifications. Pull to try again."
        }
        isLoading = false
    }
}

/// The bell in every tab's toolbar, with the unread count. Opens the
/// inbox via `AppTabRouter.showInbox` so a push tap can open it too.
struct InboxButton: View {
    @Environment(AppTabRouter.self) private var router

    var body: some View {
        Button {
            router.showInbox = true
        } label: {
            Image(systemName: "bell")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Theme.bone)
                .frame(width: 32, height: 32)
                .overlay(alignment: .topTrailing) {
                    let count = InboxBadge.shared.unreadCount
                    if count > 0 {
                        Text(count > 9 ? "9+" : "\(count)")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Theme.carbon)
                            .padding(.horizontal, 4)
                            .frame(minWidth: 16, minHeight: 16)
                            .background(Theme.flash, in: Capsule())
                            .offset(x: 6, y: -4)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(InboxBadge.shared.unreadCount > 0 ? "Notifications, \(InboxBadge.shared.unreadCount) unread" : "Notifications")
    }
}
