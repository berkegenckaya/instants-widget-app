import Foundation

/// Which Locket-style caption pill an instant carries — mirrors the
/// `caption_kind` check constraint in migration `00020`.
public enum CaptionKind: String, CaseIterable, Sendable {
    case text
    case review
    case location
    case time
    case streak
    case zodiac
    case party
    case ootd
    case missYou = "miss_you"

    /// The decorative presets have fixed wording.
    public var presetText: String? {
        switch self {
        case .party: "Party Time!"
        case .ootd: "OOTD"
        case .missYou: "Miss you"
        default: nil
        }
    }
}

/// Background swatch for a plain-text caption — mirrors `caption_color`.
public enum CaptionColor: String, CaseIterable, Sendable {
    case dark, cream, gray, blue, sky
}

/// Everything needed to draw one caption pill (see `CaptionPill`). The
/// caption's readable content always lives in `text` (the `caption`
/// column), so anything that only understands plain captions still shows
/// something sensible.
public struct CaptionStyle: Hashable, Sendable {
    public var kind: CaptionKind
    public var color: CaptionColor
    /// 1–5, `.review` only.
    public var rating: Int?
    public var text: String

    public init(kind: CaptionKind, color: CaptionColor = .dark, rating: Int? = nil, text: String) {
        self.kind = kind
        self.color = color
        self.rating = rating
        self.text = text
    }

    /// From stored columns. Nil when there's nothing to draw. An unknown
    /// or missing kind falls back to a plain dark text pill.
    public init?(kindRaw: String?, colorRaw: String?, rating: Int?, text: String?) {
        let kind = kindRaw.flatMap(CaptionKind.init(rawValue:)) ?? .text
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let hasRating = kind == .review && rating != nil
        guard !trimmed.isEmpty || hasRating || kind.presetText != nil else { return nil }
        self.kind = kind
        self.color = colorRaw.flatMap(CaptionColor.init(rawValue:)) ?? .dark
        self.rating = kind == .review ? rating.map { min(max($0, 1), 5) } : nil
        self.text = trimmed.isEmpty ? (kind.presetText ?? "") : trimmed
    }

    /// Whether the user types this caption's text (vs. it being generated).
    public var isEditableText: Bool {
        kind == .text || kind == .review
    }

    // MARK: - Generated captions

    /// e.g. "♎ Libra Season" for the sun sign whose season `date` is in.
    public static func zodiacSeason(for date: Date, calendar: Calendar = .current) -> String {
        let month = calendar.component(.month, from: date)
        let day = calendar.component(.day, from: date)
        // (first month, first day, symbol, name), in calendar order.
        let signs: [(Int, Int, String, String)] = [
            (1, 20, "♒", "Aquarius"), (2, 19, "♓", "Pisces"), (3, 21, "♈", "Aries"),
            (4, 20, "♉", "Taurus"), (5, 21, "♊", "Gemini"), (6, 21, "♋", "Cancer"),
            (7, 23, "♌", "Leo"), (8, 23, "♍", "Virgo"), (9, 23, "♎", "Libra"),
            (10, 23, "♏", "Scorpio"), (11, 22, "♐", "Sagittarius"), (12, 22, "♑", "Capricorn"),
        ]
        var current = signs[signs.count - 1] // Capricorn wraps into January.
        for sign in signs where (month, day) >= (sign.0, sign.1) {
            current = sign
        }
        return "\(current.2) \(current.3) Season"
    }
}
