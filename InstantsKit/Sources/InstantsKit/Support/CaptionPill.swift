import SwiftUI

/// The one drawing of a caption, shared by the widget, the feed viewer,
/// the Calendar and the capture review — so a caption looks the same
/// everywhere and is always crisp (it's drawn, not baked into the photo).
///
/// Colors here are the caption's *content*, sitting on the photo — not
/// app chrome — which is why they go beyond the Theme palette. CLAUDE.md's
/// "Design" section records this as a deliberate exception.
public struct CaptionPill: View {
    public let style: CaptionStyle
    /// 1 = the in-app size. The small widget uses ~0.7.
    public var scale: CGFloat
    /// Capture review only: makes the text editable in place (the pill
    /// itself is the text field, Locket-style) and the stars tappable.
    private let editableText: Binding<String>?
    private let prompt: String
    private let onRate: ((Int) -> Void)?
    private let focus: FocusState<Bool>.Binding?

    public init(style: CaptionStyle, scale: CGFloat = 1) {
        self.style = style
        self.scale = scale
        self.editableText = nil
        self.prompt = ""
        self.onRate = nil
        self.focus = nil
    }

    public init(
        editing style: CaptionStyle,
        text: Binding<String>,
        prompt: String,
        focus: FocusState<Bool>.Binding? = nil,
        onRate: ((Int) -> Void)? = nil
    ) {
        self.style = style
        self.scale = 1
        self.editableText = text
        self.prompt = prompt
        self.focus = focus
        self.onRate = onRate
    }

    public var body: some View {
        HStack(spacing: 6 * scale) {
            leading
            if let editableText {
                // The hidden Text sizes the pill to its content (capped by
                // the caller's frame); the field fills exactly that width.
                ZStack(alignment: .leading) {
                    Text(editableText.wrappedValue.isEmpty ? prompt : editableText.wrappedValue)
                        .lineLimit(1)
                        .hidden()
                    field(editableText)
                }
            } else if !style.text.isEmpty {
                Text(style.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .font(.system(size: 16 * scale, weight: .semibold, design: .rounded))
        .foregroundStyle(foreground)
        .tint(foreground)
        .padding(.horizontal, 14 * scale)
        .padding(.vertical, 8 * scale)
        .background(background, in: Capsule())
    }

    @ViewBuilder
    private func field(_ text: Binding<String>) -> some View {
        let base = TextField("", text: text, prompt: Text(prompt).foregroundStyle(foreground.opacity(0.55)))
            .lineLimit(1)
            .submitLabel(.done)
        if let focus {
            base.focused(focus)
        } else {
            base
        }
    }

    @ViewBuilder
    private var leading: some View {
        switch style.kind {
        case .review:
            HStack(spacing: 1 * scale) {
                ForEach(1...5, id: \.self) { star in
                    let filled = star <= (style.rating ?? 0)
                    let image = Image(systemName: filled ? "star.fill" : "star")
                        .foregroundStyle(filled ? Theme.flash : foreground.opacity(0.5))
                    if let onRate {
                        Button { onRate(star) } label: { image }
                            .buttonStyle(.plain)
                    } else {
                        image
                    }
                }
            }
            .font(.system(size: 13 * scale, weight: .bold))
        case .location:
            Image(systemName: "location.fill")
        case .time:
            Image(systemName: "clock.fill")
        case .streak:
            Image(systemName: "flame.fill")
        case .party:
            Text("🪩")
        case .ootd:
            Text("🕶️")
        case .missYou:
            Text("🥰")
        case .text, .zodiac:
            EmptyView()
        }
    }

    private var foreground: Color {
        switch style.kind {
        case .text:
            switch style.color {
            case .cream, .sky: return Theme.carbon
            case .dark, .gray, .blue: return Theme.bone
            }
        case .streak, .party, .ootd: return Theme.carbon
        case .zodiac: return Color(red: 0.60, green: 0.18, blue: 0.29)
        case .missYou: return .white
        case .review, .location, .time: return Theme.bone
        }
    }

    private var background: AnyShapeStyle {
        switch style.kind {
        case .text:
            switch style.color {
            case .dark: return AnyShapeStyle(Theme.carbon.opacity(0.78))
            case .cream: return AnyShapeStyle(Theme.bone)
            case .gray: return AnyShapeStyle(Theme.fog)
            case .blue: return AnyShapeStyle(Color(red: 0.23, green: 0.44, blue: 0.85))
            case .sky: return AnyShapeStyle(Color(red: 0.49, green: 0.69, blue: 0.90))
            }
        case .streak:
            return AnyShapeStyle(Theme.flash)
        case .zodiac:
            return AnyShapeStyle(LinearGradient(
                colors: [Color(red: 0.96, green: 0.76, blue: 0.81), Color(red: 0.98, green: 0.86, blue: 0.90)],
                startPoint: .leading, endPoint: .trailing
            ))
        case .party:
            return AnyShapeStyle(LinearGradient(
                colors: [Color(red: 0.62, green: 0.95, blue: 0.80), Color(red: 0.96, green: 0.96, blue: 0.55)],
                startPoint: .leading, endPoint: .trailing
            ))
        case .ootd:
            return AnyShapeStyle(Color.white)
        case .missYou:
            return AnyShapeStyle(Color(red: 0.85, green: 0.23, blue: 0.17))
        case .review, .location, .time:
            return AnyShapeStyle(Theme.carbon.opacity(0.78))
        }
    }
}

/// Swatch color for the caption sheet's color picker.
public extension CaptionColor {
    var swatch: Color {
        switch self {
        case .dark: Theme.carbon
        case .cream: Theme.bone
        case .gray: Theme.fog
        case .blue: Color(red: 0.23, green: 0.44, blue: 0.85)
        case .sky: Color(red: 0.49, green: 0.69, blue: 0.90)
        }
    }
}
