import SwiftUI
import InstantsKit

/// Who has seen one of your instants, and how they reacted.
struct InstantActivitySheet: View {
    let instant: Instant

    @State private var viewers: [InstantViewer] = []
    @State private var reactionsByUser: [UUID: String] = [:]
    @State private var isLoading = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Seen by")
                    .font(.headline)
                    .foregroundStyle(Theme.bone)

                if viewers.isEmpty {
                    Text(isLoading ? "Loading…" : "No one yet.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.fog)
                }

                ForEach(viewers) { entry in
                    HStack(spacing: 12) {
                        AvatarView(profile: entry.viewer)
                        VStack(alignment: .leading, spacing: 2) {
                            UsernameWithMood(profile: entry.viewer)
                                .foregroundStyle(Theme.bone)
                            Text(entry.viewedAt.formatted(.relative(presentation: .named)))
                                .font(.caption)
                                .foregroundStyle(Theme.fog)
                        }
                        Spacer()
                        if let emoji = reactionsByUser[entry.id] {
                            Text(emoji).font(.title3)
                        }
                    }
                    .padding(.vertical, 10)
                    .padding(.horizontal, 12)
                    .background(Theme.slate)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
                }

                Text("Counts photos opened in the app and widget taps — iOS doesn't tell us when someone just glances at the widget.")
                    .font(.footnote)
                    .foregroundStyle(Theme.fog)
                    .padding(.top, 4)
            }
            .padding(20)
        }
        .background(Theme.carbon)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task {
            async let fetchedViewers = InstantViewRepository.shared.fetchViewers(instantID: instant.id)
            async let fetchedReactors = ReactionRepository.shared.reactors(of: instant.id)
            viewers = (try? await fetchedViewers) ?? []
            let reactors = (try? await fetchedReactors) ?? []
            reactionsByUser = Dictionary(reactors.map { ($0.id, $0.emoji) }, uniquingKeysWith: { first, _ in first })
            isLoading = false
        }
    }
}
