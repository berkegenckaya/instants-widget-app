import SwiftUI

/// Phase 1 scaffold placeholder. Replaced by real navigation (auth →
/// friends/capture) once Phase 2 (auth) lands — see CLAUDE.md build phase
/// checklist for what's next.
struct ContentView: View {
    private let phases = [
        "1. Project scaffold — done",
        "2. Auth & profile (Sign in with Apple)",
        "3. Friend graph",
        "4. Capture & upload",
        "5. Widget",
        "6. Push-driven freshness",
        "7. Polish",
        "8. Deployment"
    ]

    var body: some View {
        NavigationStack {
            List(phases, id: \.self) { phase in
                Text(phase)
            }
            .navigationTitle("Instants")
        }
    }
}

#Preview {
    ContentView()
}
