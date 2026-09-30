import SwiftUI
import WidgetKit
import InstantsKit

/// Bridges "I have friends and photos in Supabase" to "my widget shows
/// them" — syncs `FriendInstantsSyncService` into the App Group cache and
/// asks WidgetKit to reload. Also doubles as the manual refresh path
/// until Phase 6 (push-driven freshness) exists. Reached from
/// `ProfileView`'s General section as "Widget sync status" — the
/// Widgets *card grid* itself (one card per group) now lives directly on
/// `ProfileView`, since that's the screen someone thinks of as "my
/// widgets" (see the 2026-09-27 changelog entry); this screen is just
/// the how-to-add instructions + per-friend sync troubleshooting.
struct WidgetSetupView: View {
    @State private var friendInstants: [FriendInstant] = []
    @State private var isSyncing = false
    @State private var errorMessage: String?
    @State private var lastSyncedAt: Date?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                WidgetPreviewMockup()
                    .frame(maxWidth: .infinity)

                instructions

                section(title: "Friends") {
                    if friendInstants.isEmpty {
                        Text(isSyncing ? "Syncing…" : "No friends yet, or not synced.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.fog)
                    } else {
                        ForEach(friendInstants) { item in
                            friendRow(item)
                        }
                    }
                }

                if let lastSyncedAt {
                    Text("Last synced \(lastSyncedAt.formatted(date: .omitted, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(Theme.fog)
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }

                Button {
                    Task { await sync() }
                } label: {
                    Group {
                        if isSyncing {
                            ProgressView().tint(Theme.carbon)
                        } else {
                            Text("Sync Now")
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                }
                .foregroundStyle(Theme.carbon)
                .background(Theme.bone)
                .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
                .disabled(isSyncing)
            }
            .padding(20)
        }
        .background(Theme.carbon)
        .navigationTitle("Widget")
        .task { await sync() }
    }

    private var instructions: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Add the widget")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.fog)
            Text("Long-press your home screen → tap “+” → search “Instants” → add it. It shows every friend by default — long-press the widget and choose a specific group instead if you've made one (see Widgets on your Profile). Tap the widget to cycle through that group's photos.")
                .font(.subheadline)
                .foregroundStyle(Theme.bone)
        }
    }

    private func friendRow(_ item: FriendInstant) -> some View {
        HStack {
            Text(item.friend.username)
                .foregroundStyle(Theme.bone)
            Spacer()
            Text(item.cachedImageFileName != nil ? "Photo synced" : "No photo yet")
                .font(.footnote)
                .foregroundStyle(Theme.fog)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .background(Theme.slate)
        .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
    }

    private func section<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.fog)
            VStack(spacing: 1) {
                content()
            }
        }
    }

    private func sync() async {
        errorMessage = nil
        isSyncing = true
        defer { isSyncing = false }
        do {
            friendInstants = try await FriendInstantsSyncService.shared.sync()
            WidgetCenter.shared.reloadAllTimelines()
            lastSyncedAt = .now
        } catch is CancellationError {
            // See FriendsFeedViewModel.load() — expected when this
            // screen is left mid-sync, not a real error.
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

#Preview {
    NavigationStack {
        WidgetSetupView()
    }
}
