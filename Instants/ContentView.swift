import SwiftUI
import InstantsKit

/// Destinations reachable from the signed-in home screen. A real one grows
/// this enum as each phase's navigation lands (Capture, Widget setup, …).
enum Route: Hashable {
    case friends
}

/// The signed-in home screen. Still a phase-tracker placeholder — real
/// navigation (friends/capture/widget) replaces this as those phases land.
/// Reached only via `RootView` once a session + profile both exist.
struct ContentView: View {
    private let phases = [
        "1. Project scaffold — done",
        "2. Auth & profile (Sign in with Apple) — done",
        "3. Friend graph — done",
        "4. Capture & upload",
        "5. Widget",
        "6. Push-driven freshness",
        "7. Polish",
        "8. Deployment"
    ]
    /// Index of the one row with real navigation so far — everything else
    /// is still a plain phase-tracker line. Grows as each phase lands.
    private let friendGraphPhaseIndex = 2

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(phases.enumerated()), id: \.offset) { index, phase in
                        if index == friendGraphPhaseIndex {
                            NavigationLink(value: Route.friends) {
                                Text(phase)
                                    .foregroundStyle(Theme.bone)
                                    .padding(.vertical, 14)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        } else {
                            Text(phase)
                                .foregroundStyle(Theme.bone)
                                .padding(.vertical, 14)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if index < phases.count - 1 {
                            Rectangle()
                                .fill(Theme.line)
                                .frame(height: 1)
                        }
                    }
                }
                .padding(.horizontal, 20)
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .friends:
                    FriendsView()
                }
            }
            .background(Theme.carbon)
            .navigationTitle("Instants")
            .toolbarBackground(Theme.carbon, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Sign Out") {
                        Task { try? await AuthService.shared.signOut() }
                    }
                    .foregroundStyle(Theme.fog)
                }
            }
        }
    }
}

#Preview {
    ContentView()
}
