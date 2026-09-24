import SwiftUI
import WidgetKit
import AppIntents
import InstantsKit

struct InstantWidgetView: View {
    var entry: InstantEntry

    var body: some View {
        if entry.groupID == nil {
            // No group configured yet — user hasn't edited this widget.
            // In practice rare: GroupEntityQuery.defaultResult() pre-
            // fills the default "All Friends" group on a fresh add.
            emptyState(text: "Long-press to\nchoose a group")
        } else if entry.stack.isEmpty {
            emptyState(text: "No one in\nthis group yet")
        } else if let current = entry.current,
                  let fileName = current.cachedImageFileName,
                  let data = ImageCache.data(forFileName: fileName),
                  let uiImage = UIImage(data: data) {
            stackedPhoto(uiImage: uiImage, current: current)
        } else {
            // A member is selected but has no cached photo yet.
            emptyState(text: "Waiting for\n\(entry.current?.friend.username ?? "")'s\nfirst instant")
        }
    }

    /// The front photo, full-bleed, with a couple of "ghost" card edges
    /// peeking from behind when the group has more than one member —
    /// the same no-shadow, hairline-border visual language
    /// `RecentPhotosStack` uses in the capture flow, kept intentionally
    /// simple here given a widget's tight rendering budget. Tapping
    /// anywhere advances to the next member in place — no app launch.
    private func stackedPhoto(uiImage: UIImage, current: FriendInstant) -> some View {
        Button(intent: AdvanceGroupStackIntent(groupID: entry.groupID ?? UUID())) {
            ZStack(alignment: .bottom) {
                if entry.stack.count > 1 {
                    RoundedRectangle(cornerRadius: Theme.controlRadius)
                        .stroke(Theme.line, lineWidth: 1)
                        .background(Theme.slate.clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius)))
                        .padding(.top, 10)
                        .padding(.horizontal, 6)
                }

                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
                    .padding(entry.stack.count > 1 ? 4 : 0)

                // Caption/emoji, if the friend added one — the only text
                // ever drawn over a photo, and only when there's real
                // content to show. See CLAUDE.md "Design" for why the
                // photo otherwise carries zero chrome.
                if let caption = current.instant?.caption, !caption.isEmpty {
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
                        .padding(entry.stack.count > 1 ? 4 : 0)
                }
            }
        }
        .buttonStyle(.plain)
        .containerBackground(.black, for: .widget)
    }

    private func emptyState(text: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "person.2.crop.square.stack")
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
            intent: GroupPickerIntent.self,
            provider: InstantTimelineProvider()
        ) { entry in
            InstantWidgetView(entry: entry)
        }
        .configurationDisplayName("Instant")
        .description("Shows a group's members' instants — tap to see the next one.")
        .supportedFamilies([.systemSmall, .systemMedium])
        // Without this, WidgetKit adds its own default padding around
        // content (since iOS 17) — the photo should fill the entire tile
        // edge-to-edge, not sit inset inside a system margin.
        .contentMarginsDisabled()
    }
}
