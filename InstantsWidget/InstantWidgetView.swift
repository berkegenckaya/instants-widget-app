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
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFill()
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
        VStack {
            Image(systemName: "person.crop.circle.dashed")
                .font(.title)
            Text(text)
                .font(.caption)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(.secondary)
        .containerBackground(.fill.tertiary, for: .widget)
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
    }
}
