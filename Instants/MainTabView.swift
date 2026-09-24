import SwiftUI
import InstantsKit

/// The signed-in app's real navigation shell — replaced the Phase 1-6
/// phase-tracker placeholder (`ContentView`) once every phase had a real
/// screen to link to. Reached only via `RootView` once a session +
/// profile both exist.
struct MainTabView: View {
    var body: some View {
        TabView {
            NavigationStack {
                ProfileView()
            }
            .tabItem { Label("Profile", systemImage: "person.crop.circle") }

            NavigationStack {
                FriendsView()
            }
            .tabItem { Label("Friends", systemImage: "person.2") }

            NavigationStack {
                GroupsView()
            }
            .tabItem { Label("Groups", systemImage: "person.2.crop.square.stack") }

            NavigationStack {
                CaptureView()
            }
            .tabItem { Label("Capture", systemImage: "camera") }

            NavigationStack {
                WidgetSetupView()
            }
            .tabItem { Label("Widget", systemImage: "square.grid.2x2") }
        }
        .tint(Theme.bone)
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
