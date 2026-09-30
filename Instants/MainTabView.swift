import SwiftUI
import InstantsKit

/// The signed-in app's navigation shell: three tabs — Calendar, Capture
/// (selected on launch), Social — matching the order the user asked
/// for. Profile is a sheet reached from a corner button on every tab,
/// not a tab itself (see `AppTabRouter`'s doc comment and the
/// 2026-09-27/28 changelog entries).
struct MainTabView: View {
    @Bindable private var router = AppTabRouter.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView(selection: $router.selection) {
            NavigationStack {
                CalendarView()
            }
            .tabItem { Label("Calendar", systemImage: "calendar") }
            .tag(AppTab.calendar)

            NavigationStack {
                CaptureView()
            }
            .tabItem { Label("Capture", systemImage: "camera") }
            .tag(AppTab.capture)

            NavigationStack {
                FriendsView()
            }
            .tabItem { Label("Social", systemImage: "person.2") }
            .tag(AppTab.social)
        }
        .environment(router)
        .tint(Theme.bone)
        .sheet(isPresented: $router.showInbox, onDismiss: {
            Task { await InboxBadge.shared.refresh() }
        }) {
            InboxView()
                .environment(router)
        }
        .task { await InboxBadge.shared.refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await InboxBadge.shared.refresh() } }
        }
        .onAppear {
            // Tab bar chrome doesn't pick up Theme automatically the way
            // SwiftUI views do — set it once so it matches the rest of
            // the app instead of the system default light/blurred bar.
            let appearance = UITabBarAppearance()
            appearance.configureWithOpaqueBackground()
            appearance.backgroundColor = UIColor(Theme.carbon)
            UITabBar.appearance().standardAppearance = appearance
            UITabBar.appearance().scrollEdgeAppearance = appearance
        }
    }
}

#Preview {
    MainTabView()
}
