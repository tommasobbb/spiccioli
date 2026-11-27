import SwiftUI

/// The app's colours, named by what they mean, not by their tint ("B rivista", 2026-11-27).
/// One colour, one meaning; on a screen roughly 60% neutrals, 30% accent, 10% attention and positive.
/// Never red or green for amounts. Light only for now: dark mode is a later decision.
enum Palette {
    /// Cobalt: the app itself. Primary buttons, the +, the active tab, "Sì", selected chips,
    /// toggles, the month hero card.
    static let accent = Color(hex: 0x2F4BFF)
    /// Cobalt-soft: action icons in lists, the active tab's background, quiet chips.
    static let accentSoft = Color(hex: 0xD6DDFF)
    /// The hero card's fill, a slight diagonal gradient of the accent.
    static var accentGradient: LinearGradient {
        LinearGradient(
            colors: [Color(hex: 0x3D58FF), Color(hex: 0x2340F0)],
            startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    /// Text and icons on the accent.
    static let onAccent = Color.white

    /// Tangerine: attention only. "Da vedere", badges, warnings. Also the mascot.
    static let attention = Color(hex: 0xFF7A1A)
    /// A warning card is white with this faint orange, never full orange.
    static let attentionTint = Color(hex: 0xFFF1E5)

    /// Lime: positive only. Money coming in, "saldato", progress, success toasts.
    static let positive = Color(hex: 0xC6F432)

    /// Dark orange: only the text of an action that takes something away ("Esci", "Scollega").
    /// Not red: red never appears, not even for danger.
    static let destructive = Color(hex: 0xC2410C)

    /// Satispay's own red, only on its account badge (as in the mockup). We have no other
    /// brand's colours, so banks are ink (`BankMark`).
    static let satispay = Color(hex: 0xFF3D3D)

    /// Cool white behind every screen.
    static let background = Color(hex: 0xF5F6FA)
    /// Cards and sheets.
    static let surface = Color.white
    /// Text.
    static let ink = Color(hex: 0x111111)
    /// Secondary text.
    static let muted = Color(hex: 0x5E6574)
    /// Ghost buttons, chips, the segmented control's track.
    static let fill = Color(hex: 0x111111).opacity(0.06)
    /// Separators between rows.
    static let hairline = Color(hex: 0x111111).opacity(0.06)
}

/// The category pastels: only in the small category badge and in charts, never as a card
/// background.
enum CategoryPastel: CaseIterable {
    case cobalt, peach, lime, butter, mint, lilac, rose

    var color: Color {
        switch self {
        case .cobalt: Color(hex: 0xD6DDFF)
        case .peach: Color(hex: 0xFFD9BD)
        case .lime: Color(hex: 0xE9F9B8)
        case .butter: Color(hex: 0xFFEFA8)
        case .mint: Color(hex: 0xCFF3E6)
        case .lilac: Color(hex: 0xE7DCFF)
        case .rose: Color(hex: 0xFFD3CC)
        }
    }
}

extension Color {
    /// `Color(hex: 0x2F4BFF)`: an sRGB colour written as in the mockups.
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity)
    }
}
