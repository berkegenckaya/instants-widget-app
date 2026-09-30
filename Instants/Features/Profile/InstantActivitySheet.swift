import SwiftUI
import InstantsKit

/// Who has seen one of your instants, and how they reacted.
struct InstantActivitySheet: View {
    let instant: Instant

    @State private var viewers: [InstantViewer] = []
    @State private var reactionsByUser: [UUID: String] = [:]
    @State private var replies: [InstantReply] = []
    @State private var isLoading = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if !replies.isEmpty {
                    Text("Replies")
                        .font(.headline)
                        .foregroundStyle(Theme.bone)
                    ForEach(replies) { reply in
                        replyRow(reply)
                    }
                    Text("Only you can see replies to your instants.")
                        .font(.footnote)
                        .foregroundStyle(Theme.fog)
                        .padding(.bottom, 8)
                }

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
            async let fetchedReplies = ReplyRepository.shared.replies(to: instant.id)
            viewers = (try? await fetchedViewers) ?? []
            replies = (try? await fetchedReplies) ?? []
            let reactors = (try? await fetchedReactors) ?? []
            reactionsByUser = Dictionary(reactors.map { ($0.id, $0.emoji) }, uniquingKeysWith: { first, _ in first })
            isLoading = false
        }
    }

    /// Report/block live on each reply (App Review Guideline 1.2 — user-
    /// generated text needs both).
    private func replyRow(_ reply: InstantReply) -> some View {
        HStack(alignment: .top, spacing: 12) {
            AvatarView(profile: reply.sender)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    UsernameWithMood(profile: reply.sender)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.bone)
                    Text(reply.createdAt.formatted(.relative(presentation: .named)))
                        .font(.caption)
                        .foregroundStyle(Theme.fog)
                }
                Text([reply.emoji, reply.body].compactMap { $0 }.joined(separator: " "))
                    .font(.subheadline)
                    .foregroundStyle(Theme.bone)
            }
            Spacer(minLength: 0)
            UserModerationMenu(profile: reply.sender, instantID: instant.id) {
                replies.removeAll { $0.sender.id == reply.sender.id }
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .background(Theme.slate)
        .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
    }
}
