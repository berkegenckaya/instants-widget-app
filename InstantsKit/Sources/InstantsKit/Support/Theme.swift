import SwiftUI

/// The app's design tokens — shared by the app and widget targets so a
/// friend's photo tile and the app around it are visually one product.
/// See CLAUDE.md "Design" for the reasoning behind this specific palette.
///
/// Deliberately code-defined rather than an Assets.xcassets color set:
/// the widget extension has no asset catalog of its own, and one Swift
/// source of truth avoids the two targets' colors drifting apart.
///
/// Fixed dark palette by design — Instants always renders dark regardless
/// of the system appearance setting (like Instagram/VSCO/Locket), because
/// a light UI would compete with friends' photos for attention instead of
/// staging them. See `InstantsApp.preferredColorScheme(.dark)`.
public enum Theme {
    /// Ground — near-black, not pure black.
    public static let carbon = Color(hex: 0x121214)
    /// Raised surface (rows, sheets). No drop shadows are used with it.
    public static let slate = Color(hex: 0x1C1C1F)
    /// Hairline dividers — used only where they encode real structure.
    public static let line = Color(hex: 0x2A2A2E)
    /// Primary text/icon color — a soft warm white, not pure #FFFFFF.
    public static let bone = Color(hex: 0xF2F1ED)
    /// Secondary text.
    public static let fog = Color(hex: 0x8B8B92)
    /// The one accent color. Reserved for the capture/record moment and
    /// active-selection state only — never used as a general CTA color.
    public static let flash = Color(hex: 0xF5C84C)

    /// Consistent small corner radius for tap targets — not applied
    /// decoratively everywhere.
    public static let controlRadius: CGFloat = 10
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}
