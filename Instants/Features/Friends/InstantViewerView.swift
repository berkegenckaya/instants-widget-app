import SwiftUI
import InstantsKit

/// Full-screen, swipeable look at friends' current instants — a Locket-
/// style carousel rather than a single dismiss-and-reopen sheet. Swiping
/// moves between friends (only ones with a current instant are ever
/// passed in — see `FriendsView.postedItems`). Each page has its own
/// one-tap emoji reactions; landing on a page counts as "seen" for that
/// instant (see `InstantViewRepository`).
struct InstantViewerView: View {
    let items: [FriendInstant]
    var onBlocked: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @State private var selection: Int
    @State private var myReaction: String?
    @State private var replyText = ""
    @State private var isSendingReply = false
    @State private var replyNotice: String?
    @FocusState private var replyFocused: Bool

    init(items: [FriendInstant], startIndex: Int, onBlocked: @escaping () -> Void = {}) {
        self.items = items
        self.onBlocked = onBlocked
        _selection = State(initialValue: startIndex)
    }

    /// Clamped — `items` is a snapshot and never empty (see FriendsView),
    /// but an out-of-range page must never crash the viewer.
    private var current: FriendInstant { items[min(max(selection, 0), items.count - 1)] }

    var body: some View {
        TabView(selection: $selection) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                photo(item)
                    .tag(index)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .background(Theme.carbon)
        .ignoresSafeArea()
        .overlay(alignment: .top) { topBar }
        // An inset (not an overlay) so the reply field rides above the
        // keyboard; the photo underneath still ignores the safe area.
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .task(id: selection) {
            // Clear first: the previous friend's reaction used to stay
            // highlighted on the new page until this fetch returned.
            myReaction = nil
            replyText = ""
            replyNotice = nil
            guard let instant = current.instant else { return }
            await InstantViewRepository.shared.recordView(of: instant.id)
            myReaction = try? await ReactionRepository.shared.myReaction(to: instant.id)
        }
    }

    /// Decoded off the main thread and cached (see `CachedPhotoView`) —
    /// used to read + decode the full JPEG synchronously in `body` for
    /// every page on every re-render. Instants are uploaded at most
    /// `InstantImageSpec.maxDimension` px, so that's the decode cap.
    private func photo(_ item: FriendInstant) -> some View {
        CachedPhotoView(
            fileName: item.cachedImageFileName,
            maxPixel: InstantImageSpec.maxDimension,
            contentMode: .fit,
            placeholder: Theme.carbon
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .foregroundStyle(Theme.bone)
                    .frame(width: 40, height: 40)
            }
            .accessibilityLabel("Close")

            AvatarView(profile: current.friend, size: 32)
            UsernameWithMood(profile: current.friend)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.bone)

            Spacer()

            UserModerationMenu(profile: current.friend, instantID: current.instant?.id) {
                onBlocked()
                dismiss()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .padding(.top, 8)
        .background(
            LinearGradient(colors: [.black.opacity(0.6), .black.opacity(0)], startPoint: .top, endPoint: .bottom)
        )
    }

    private var bottomBar: some View {
        VStack(spacing: 14) {
            if let captionStyle = current.instant?.captionStyle {
                CaptionPill(style: captionStyle)
            }

            HStack(spacing: 10) {
                ForEach(ReactionRepository.options, id: \.self) { emoji in
                    Button {
                        toggle(emoji)
                    } label: {
                        Text(emoji)
                            .font(.system(size: 26))
                            .frame(width: 52, height: 52)
                            .background(Theme.slate.opacity(0.9))
                            .overlay(
                                Circle().stroke(myReaction == emoji ? Theme.flash : Theme.line, lineWidth: myReaction == emoji ? 2 : 1)
                            )
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
            }

            replyBar
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .padding(.bottom, 16)
        .background(
            LinearGradient(colors: [.black.opacity(0), .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    /// A private reply to the poster (migration 00021) — only they see it.
    /// The reaction you've picked, if any, is sent along with the text.
    private var replyBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField(
                    "",
                    text: $replyText,
                    prompt: Text("Reply to \(current.friend.username)…").foregroundStyle(Theme.fog),
                    axis: .vertical
                )
                .lineLimit(1...3)
                .foregroundStyle(Theme.bone)
                .focused($replyFocused)
                .submitLabel(.send)
                .onSubmit { Task { await sendReply() } }
                .onChange(of: replyText) { _, newValue in
                    let clamped = ReplyRepository.clamped(newValue)
                    if clamped != newValue { replyText = clamped }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Theme.slate.opacity(0.9), in: RoundedRectangle(cornerRadius: 20))

                Button {
                    Task { await sendReply() }
                } label: {
                    Group {
                        if isSendingReply {
                            ProgressView().tint(Theme.carbon)
                        } else {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 16, weight: .bold))
                        }
                    }
                    .foregroundStyle(Theme.carbon)
                    .frame(width: 40, height: 40)
                    .background(Theme.bone, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(isSendingReply || replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .opacity(replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.4 : 1)
                .accessibilityLabel("Send reply")
            }
            if let replyNotice {
                Text(replyNotice)
                    .font(.footnote)
                    .foregroundStyle(Theme.fog)
            }
        }
    }

    private func sendReply() async {
        guard let instant = current.instant, !isSendingReply else { return }
        let text = replyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        isSendingReply = true
        defer { isSendingReply = false }
        do {
            try await ReplyRepository.shared.send(to: instant.id, body: text, emoji: myReaction)
            replyText = ""
            replyFocused = false
            replyNotice = "Sent — only \(current.friend.username) can see it."
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch {
            replyNotice = "Couldn't send. Try again."
        }
    }

    private func toggle(_ emoji: String) {
        guard let instant = current.instant else { return }
        let previous = myReaction
        let removing = previous == emoji
        myReaction = removing ? nil : emoji
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        Task {
            do {
                if removing {
                    try await ReactionRepository.shared.removeReaction(from: instant.id)
                } else {
                    try await ReactionRepository.shared.react(to: instant.id, emoji: emoji)
                }
            } catch {
                // Only roll back if we're still on that photo — not onto
                // whatever page the user swiped to meanwhile.
                if current.instant?.id == instant.id { myReaction = previous }
            }
        }
    }
}
