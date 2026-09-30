import SwiftUI
import WidgetKit
import AppIntents
import InstantsKit

struct InstantWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    var entry: InstantEntry

    var body: some View {
        switch family {
        case .accessoryCircular:
            accessoryCircular
        case .accessoryRectangular:
            accessoryRectangular
        case .accessoryInline:
            accessoryInline
        default:
            homeBody
        }
    }

    // MARK: - Home screen (small / medium)

    @ViewBuilder
    private var homeBody: some View {
        if entry.groupID == nil {
            // No group configured yet — user hasn't edited this widget.
            // In practice rare: GroupEntityQuery.defaultResult() pre-
            // fills the default "All Friends" group on a fresh add.
            emptyState(text: "Long-press to\nchoose a group")
        } else if entry.stack.isEmpty {
            // Nobody is in the group at all — nothing to advance to.
            emptyState(text: "No one in\nthis group yet")
        } else if let featured = entry.featured {
            if family == .systemMedium && entry.photoIndices.count > 1 {
                Button(intent: advanceIntent) { mediumTiles }
                    .buttonStyle(.plain)
                    .containerBackground(.black, for: .widget)
            } else {
                homeSingleTileTapTarget(featured)
                    .containerBackground(.black, for: .widget)
            }
        } else {
            // Members exist but none has a current photo. Friends who
            // haven't posted are skipped instead of shown as "waiting for
            // X" (product decision 2026-09-30), so there's no one to
            // show — tapping opens Capture to post your own.
            Link(destination: WidgetDeepLink.capture) {
                emptyState(text: "No new\ninstants yet")
            }
        }
    }

    /// The single-tile home surface (small widget, or medium with just
    /// one member who has a photo): `Button(intent:)` when there's someone
    /// else to advance to, or a `Link` that opens the app instead when the
    /// shown member is the only one with a photo — `AppIntent.
    /// openAppWhenRun` has to be a static `Bool`, so that fork can't be
    /// decided inside `AdvanceGroupStackIntent.perform()`, only here at
    /// render time (see that intent's own doc comment).
    @ViewBuilder
    private func homeSingleTileTapTarget(_ featured: FriendInstant) -> some View {
        if entry.photoIndices.count >= 2 {
            Button(intent: advanceIntent) { singleTile(featured) }
                .buttonStyle(.plain)
        } else {
            Link(destination: WidgetDeepLink.capture) { singleTile(featured) }
        }
    }

    private var advanceIntent: AdvanceGroupStackIntent {
        AdvanceGroupStackIntent(groupID: entry.groupID ?? UUID())
    }

    private func photo(_ item: FriendInstant?, maxPixel: CGFloat) -> UIImage? {
        guard let fileName = item?.cachedImageFileName else { return nil }
        // Downsampled decode — full-size cached photos would blow the
        // widget's memory budget, especially three at once.
        return ImageCache.thumbnail(forFileName: fileName, maxPixel: maxPixel)
    }

    /// One friend filling the whole tile (small widget, or a medium
    /// widget whose group has a single member).
    /// Only ever called with a member who has a cached photo; the slate
    /// fallback covers the rare case the file itself can't be decoded.
    @ViewBuilder
    private func singleTile(_ current: FriendInstant) -> some View {
        if let uiImage = photo(current, maxPixel: family == .systemMedium ? 900 : 520) {
            stackedPhotoContent(uiImage: uiImage, current: current)
        } else {
            Theme.slate
        }
    }

    /// The front photo, truly edge-to-edge (the widget's own rounded
    /// corners do the clipping). When the group has more than one member,
    /// a few small dots hint that tapping cycles — instead of the old
    /// "card edge" peeking out from behind, which required insetting the
    /// photo and left visible gaps at the sides.
    private func stackedPhotoContent(uiImage: UIImage, current: FriendInstant) -> some View {
        ZStack(alignment: .bottom) {
            Image(uiImage: uiImage)
                .resizable()
                .widgetAccentedRenderingMode(.fullColor)
                .scaledToFill()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()

            // Who this is — always shown (unlike the caption below,
            // which only renders when set), so a glance at the widget
            // tells you whose photo you're looking at. Caption/emoji,
            // if the friend added one, sits underneath it in the same
            // gradient block.
            VStack(alignment: .leading, spacing: 6) {
                // The caption as its styled pill (see `CaptionPill`) —
                // drawn here, not baked into the photo, so it stays crisp.
                if let captionStyle = current.instant?.captionStyle {
                    CaptionPill(style: captionStyle, scale: family == .systemMedium ? 0.8 : 0.66)
                        .frame(maxWidth: .infinity)
                }
                Text(current.friend.displayName ?? current.friend.username)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.bone)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(
                    colors: [.black.opacity(0), .black.opacity(0.55)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
        .overlay(alignment: .topTrailing) {
            moodBadge(current.friend.moodEmoji)
                .padding(8)
        }
        .overlay(alignment: .topLeading) {
            if entry.photoIndices.count > 1 {
                pageDots.padding(10)
            }
        }
    }

    /// Position among members *with a photo* (the only ones shown),
    /// capped at 6 dots so it never grows into chrome. With more than 6,
    /// the 6 shown slide along with the featured member — a plain
    /// `prefix(6)` left no dot highlighted from the 7th person on.
    private var pageDots: some View {
        HStack(spacing: 3) {
            ForEach(Self.dotWindow(entry.photoIndices, featured: entry.featuredIndex), id: \.self) { index in
                Circle()
                    .fill(.white.opacity(index == entry.featuredIndex ? 0.95 : 0.4))
                    .frame(width: 5, height: 5)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(.black.opacity(0.3), in: Capsule())
    }

    /// Medium widget: up to three members side by side. Names are shown
    /// here (unlike the single tile) because with several photos on one
    /// surface you need to tell whose is whose.
    private var mediumTiles: some View {
        HStack(spacing: 2) {
            ForEach(entry.photoWindow(count: 3)) { item in
                mediumTile(item)
            }
        }
    }

    private func mediumTile(_ item: FriendInstant) -> some View {
        ZStack(alignment: .bottomLeading) {
            if let uiImage = photo(item, maxPixel: 500) {
                Image(uiImage: uiImage)
                    .resizable()
                    .widgetAccentedRenderingMode(.fullColor)
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            } else {
                Theme.slate
                Text(item.friend.username.prefix(1).uppercased())
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(Theme.fog)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            Text(item.friend.username)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.bone)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    LinearGradient(
                        colors: [.black.opacity(0), .black.opacity(0.6)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        }
        .overlay(alignment: .topTrailing) {
            moodBadge(item.friend.moodEmoji).padding(5)
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    static func plainCaption(_ style: CaptionStyle) -> String {
        guard style.kind == .review, let rating = style.rating else { return style.text }
        let stars = String(repeating: "★", count: rating) + String(repeating: "☆", count: 5 - rating)
        return style.text.isEmpty ? stars : "\(stars) \(style.text)"
    }

    /// Up to `maxDots` consecutive entries of `indices` that include
    /// `featured`, for the page-dot rows.
    static func dotWindow(_ indices: [Int], featured: Int?, maxDots: Int = 6) -> [Int] {
        guard indices.count > maxDots else { return indices }
        let position = featured.flatMap { indices.firstIndex(of: $0) } ?? 0
        let start = min(max(0, position - maxDots / 2), indices.count - maxDots)
        return Array(indices[start..<(start + maxDots)])
    }

    /// Small mood emoji chip — only drawn when the friend set one.
    @ViewBuilder
    private func moodBadge(_ emoji: String?) -> some View {
        if let emoji, !emoji.isEmpty {
            Text(emoji)
                .font(.system(size: 13))
                .padding(4)
                .background(.black.opacity(0.45), in: Circle())
        }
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

    // MARK: - Lock screen (accessory)

    /// Lock-screen widgets are rendered by the system in a vibrant,
    /// desaturated style — the photo is a small crop, not the hero. They
    /// only show members who have a photo (see `WidgetStack`), and tap
    /// to move to the next such member.
    private var featuredIndex: Int? { entry.featuredIndex }

    private var featured: FriendInstant? { entry.featured }

    private var lockScreenIntent: AdvanceGroupStackIntent {
        AdvanceGroupStackIntent(groupID: entry.groupID ?? UUID())
    }

    private func lockPhoto(_ item: FriendInstant?) -> UIImage? {
        photo(item, maxPixel: 240)
    }

    @ViewBuilder
    private func lockImage(_ uiImage: UIImage) -> some View {
        if renderingMode == .vibrant, let mask = LockScreenImage.vibrantMask(from: uiImage) {
            Image(uiImage: mask)
                .resizable()
                .scaledToFill()
        } else {
            Image(uiImage: uiImage)
                .resizable()
                .widgetAccentedRenderingMode(.desaturated)
                .scaledToFill()
        }
    }

    /// Both lock-screen accessories share this fork: no members at all →
    /// no tap target (nothing to advance to, matching the home screen's
    /// "no one in this group yet" state); ≥2 members with a photo → the
    /// usual advance intent; otherwise (0 or 1 member with a photo) →
    /// a `Link` that opens the app instead, same reasoning as
    /// `homeSingleTileTapTarget` above.
    @ViewBuilder
    private func lockScreenTapTarget<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        if entry.stack.isEmpty {
            content()
        } else if WidgetStack.membersWithPhotoCount(entry.stack) >= 2 {
            Button(intent: lockScreenIntent) { content() }
                .buttonStyle(.plain)
        } else {
            Link(destination: WidgetDeepLink.capture) { content() }
        }
    }

    private var accessoryCircular: some View {
        lockScreenTapTarget {
            ZStack {
                AccessoryWidgetBackground()
                if let uiImage = lockPhoto(featured) {
                    lockImage(uiImage)
                        .clipShape(Circle())
                        .overlay(Circle().strokeBorder(.primary.opacity(0.55), lineWidth: 1.5))
                } else {
                    Image(systemName: "camera.fill")
                        .font(.title3)
                }
            }
        }
        .containerBackground(.clear, for: .widget)
    }

    private var accessoryRectangular: some View {
        lockScreenTapTarget {
            HStack(spacing: 8) {
                Group {
                    if let uiImage = lockPhoto(featured) {
                        lockImage(uiImage)
                    } else {
                        Image(systemName: "camera.fill")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(width: 58, height: 58)
                .clipShape(RoundedRectangle(cornerRadius: 12))

                VStack(alignment: .leading, spacing: 2) {
                    if let featured {
                        HStack(spacing: 4) {
                            Text(featured.friend.username)
                                .font(.headline)
                                .lineLimit(1)
                            if let mood = featured.friend.moodEmoji, !mood.isEmpty {
                                Text(mood).font(.subheadline)
                            }
                        }
                        if let created = featured.instant?.createdAt {
                            Text("\(Text(created, style: .relative)) ago")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        if let captionStyle = featured.instant?.captionStyle {
                            // Lock screen is monochrome — plain text, with
                            // stars spelled out for a review.
                            Text(Self.plainCaption(captionStyle))
                                .font(.caption)
                                .lineLimit(1)
                        }
                        stackDots
                    } else {
                        Text("Instants")
                            .font(.headline)
                        Text("No new photos yet")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .containerBackground(.clear, for: .widget)
    }

    /// One dot per member with a photo, the current one filled — a hint
    /// that tapping cycles through friends.
    @ViewBuilder
    private var stackDots: some View {
        let withPhotos = entry.photoIndices
        if withPhotos.count > 1 {
            HStack(spacing: 3) {
                ForEach(Self.dotWindow(withPhotos, featured: featuredIndex), id: \.self) { index in
                    Circle()
                        .fill(index == featuredIndex ? Color.primary : Color.primary.opacity(0.35))
                        .frame(width: 5, height: 5)
                }
            }
        }
    }

    private var accessoryInline: some View {
        Group {
            if let featured {
                if let created = featured.instant?.createdAt {
                    Text("\(featured.friend.username)\(featured.friend.moodEmoji.map { " \($0)" } ?? "") · \(Text(created, style: .relative)) ago")
                } else {
                    Text(featured.friend.username)
                }
            } else {
                Text("No new instants")
            }
        }
        .containerBackground(.clear, for: .widget)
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
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
        // Without this, WidgetKit adds its own default padding around
        // content (since iOS 17) — the photo should fill the entire tile
        // edge-to-edge, not sit inset inside a system margin.
        .contentMarginsDisabled()
    }
}
