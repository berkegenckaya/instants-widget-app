import SwiftUI
import WidgetKit
import InstantsKit

struct InstantWidgetView: View {
    var entry: InstantEntry

    var body: some View {
        if let friendInstant = entry.friendInstant,
           let fileName = friendInstant.cachedImageFileName,
           let data = ImageCache.data(forFileName: fileName),
           let uiImage = UIImage(data: data) {
            ZStack(alignment: .bottom) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()

                // Caption/emoji, if the friend added one — the only text
                // ever drawn over a photo, and only when there's real
                // content to show. See CLAUDE.md "Design" for why the
                // photo otherwise carries zero chrome.
                if let caption = friendInstant.instant?.caption, !caption.isEmpty {
                    Text(caption)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.bone)
                        .lineLimit(2)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            LinearGradient(
                                colors: [.black.opacity(0), .black.opacity(0.55)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                }
            }
            .containerBackground(.black, for: .widget)
        } else if let friendInstant = entry.friendInstant {
            // Friend chosen, but no photo cached yet.
            emptyState(text: "Waiting for\n\(friendInstant.friend.username)'s\nfirst instant")
        } else {
            // No friend configured yet — user hasn't edited this widget.
            emptyState(text: "Long-press to\nchoose a friend")
        }
    }

    private func emptyState(text: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "person.crop.circle.dashed")
                .font(.title2)
            Text(text)
                .font(.caption)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(Theme.fog)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // contentMarginsDisabled() removes WidgetKit's default inset for
        // every state, including this one — add it back by hand here so
        // the empty-state text isn't flush against the tile's edge.
        .padding(16)
        .containerBackground(Theme.slate, for: .widget)
    }
}

struct InstantsWidget: Widget {
    let kind: String = "InstantsWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: FriendPickerIntent.self,
            provider: InstantTimelineProvider()
        ) { entry in
            InstantWidgetView(entry: entry)
        }
        .configurationDisplayName("Instant")
        .description("Shows a friend's latest photo.")
        .supportedFamilies([.systemSmall, .systemMedium])
        // Without this, WidgetKit adds its own default padding around
        // content (since iOS 17) — the photo should fill the entire tile
        // edge-to-edge, not sit inset inside a system margin.
        .contentMarginsDisabled()
    }
}
