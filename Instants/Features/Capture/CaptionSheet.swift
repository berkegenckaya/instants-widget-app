import SwiftUI
import InstantsKit

/// What picking a chip in `CaptionSheet` asks the review screen to do.
struct CaptionPick {
    var kind: CaptionKind
    /// `.text` swatches only.
    var color: CaptionColor?
    /// For generated captions (location, time, streak, zodiac, presets).
    var text: String?
}

/// Locket-style "Captions" sheet: a caption style per chip, grouped into
/// General and Decorative, plus the emoji-sticker entry point. Picking a
/// chip sets the photo's single caption (it replaces the previous one).
struct CaptionSheet: View {
    let currentKind: CaptionKind?
    let currentColor: CaptionColor
    /// Highest active streak among the selected groups; 0 hides the chip.
    let streak: Int
    var onPick: (CaptionPick) -> Void
    var onEmoji: () -> Void
    var onRemove: () -> Void

    @State private var locationProvider = LocationCaptionProvider()
    @State private var isLocating = false
    @State private var locationError: String?
    @Environment(\.openURL) private var openURL

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter
    }()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Captions")
                    .font(.headline)
                    .foregroundStyle(Theme.bone)
                    .frame(maxWidth: .infinity)

                section("General") {
                    chip(label: "Text", systemImage: "textformat") {
                        onPick(CaptionPick(kind: .text))
                    }
                    swatches
                    chip(label: "Review", systemImage: "star.fill", iconColor: Theme.flash) {
                        onPick(CaptionPick(kind: .review))
                    }
                    locationChip
                    pillChip(CaptionStyle(kind: .time, text: Self.timeFormatter.string(from: .now)))
                    if streak > 0 {
                        pillChip(CaptionStyle(kind: .streak, text: "\(streak)"))
                    }
                    pillChip(CaptionStyle(kind: .zodiac, text: CaptionStyle.zodiacSeason(for: .now)))
                }

                if let locationError {
                    locationErrorView(locationError)
                }

                section("Decorative") {
                    ForEach([CaptionKind.party, .ootd, .missYou], id: \.self) { kind in
                        pillChip(CaptionStyle(kind: kind, text: kind.presetText ?? ""))
                    }
                }

                section("Stickers") {
                    chip(label: "Emoji", systemImage: "face.smiling") { onEmoji() }
                }

                if currentKind != nil {
                    Button("Remove caption", role: .destructive) { onRemove() }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                }
            }
            .padding(20)
        }
        .background(Theme.carbon)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.carbon)
    }

    // MARK: - Chips

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.fog)
            FlowLayout(spacing: 10) {
                content()
            }
        }
    }

    private func chip(label: String, systemImage: String, iconColor: Color = Theme.bone, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .foregroundStyle(iconColor)
                Text(label)
                    .foregroundStyle(Theme.bone)
            }
            .font(.system(size: 17, weight: .semibold, design: .rounded))
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(Theme.slate, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    /// Generated/decorative captions are shown as the actual pill they'll
    /// become, so the sheet previews exactly what lands on the photo.
    private func pillChip(_ style: CaptionStyle) -> some View {
        Button {
            onPick(CaptionPick(kind: style.kind, text: style.text))
        } label: {
            CaptionPill(style: style, scale: 1.1)
        }
        .buttonStyle(.plain)
    }

    /// The five text-caption colors; tapping one switches to a plain text
    /// caption in that color (keeping whatever was typed).
    private var swatches: some View {
        HStack(spacing: 6) {
            ForEach(CaptionColor.allCases, id: \.self) { color in
                Button {
                    onPick(CaptionPick(kind: .text, color: color))
                } label: {
                    Circle()
                        .fill(color.swatch)
                        .frame(width: 26, height: 26)
                        .overlay(Circle().stroke(Theme.line, lineWidth: 1))
                        .overlay {
                            if currentKind == .text && currentColor == color {
                                Circle().stroke(Theme.flash, lineWidth: 2).padding(-3)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(color.rawValue) caption")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Theme.slate, in: Capsule())
    }

    private var locationChip: some View {
        Button {
            Task { await fetchLocation() }
        } label: {
            HStack(spacing: 8) {
                if isLocating {
                    ProgressView().tint(Theme.bone)
                } else {
                    Image(systemName: "location.fill")
                }
                Text("Location")
            }
            .foregroundStyle(Theme.bone)
            .font(.system(size: 17, weight: .semibold, design: .rounded))
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(Theme.slate, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(isLocating)
    }

    private func locationErrorView(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(message)
                .font(.footnote)
                .foregroundStyle(Theme.fog)
            if message == Self.deniedMessage, let url = URL(string: UIApplication.openSettingsURLString) {
                Button("Open Settings") { openURL(url) }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.bone)
            }
        }
    }

    private static let deniedMessage = "Location is off for Instants. Turn it on in Settings to add a place."

    private func fetchLocation() async {
        locationError = nil
        isLocating = true
        defer { isLocating = false }
        do {
            let place = try await locationProvider.currentPlaceName()
            onPick(CaptionPick(kind: .location, text: place))
        } catch LocationCaptionProvider.Failure.denied {
            locationError = Self.deniedMessage
        } catch {
            locationError = "Couldn't work out where you are. Try again in a moment."
        }
    }
}
