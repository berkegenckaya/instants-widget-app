import SwiftUI
import InstantsKit

/// Destinations reachable from the signed-in home screen. Grows as each
/// phase's real navigation lands.
enum Route: Hashable {
    case friends
    case capture
    case widgetSetup
}

/// The signed-in home screen. Still a phase-tracker placeholder — real
/// navigation replaces each row as that phase lands. Reached only via
/// `RootView` once a session + profile both exist.
struct ContentView: View {
    private struct PhaseRow {
        let title: String
        let route: Route?
    }

    private let rows: [PhaseRow] = [
        PhaseRow(title: "1. Project scaffold — done", route: nil),
        PhaseRow(title: "2. Auth & profile (Sign in with Apple) — done", route: nil),
        PhaseRow(title: "3. Friend graph — done", route: .friends),
        PhaseRow(title: "4. Capture & upload — done", route: .capture),
        PhaseRow(title: "5. Widget — done", route: .widgetSetup),
        PhaseRow(title: "6. Push-driven freshness", route: nil),
        PhaseRow(title: "7. Polish", route: nil),
        PhaseRow(title: "8. Deployment", route: nil)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                        rowView(row)
                        if index < rows.count - 1 {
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
                case .capture:
                    CaptureView()
                case .widgetSetup:
                    WidgetSetupView()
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

    @ViewBuilder
    private func rowView(_ row: PhaseRow) -> some View {
        let label = Text(row.title)
            .foregroundStyle(Theme.bone)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)

        if let route = row.route {
            NavigationLink(value: route) { label }
        } else {
            label
        }
    }
}

#Preview {
    ContentView()
}
