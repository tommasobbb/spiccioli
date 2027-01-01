import SwiftUI

#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

/// The app's colours, named by what they mean, not by their tint ("Due piani", 2027-01-01; the
/// dark "A notte", 2026-12-02). One colour, one meaning, the same in light and dark: cobalt is my
/// month and the screen's one main action; tangerine waits for me; lime is good news; the other
/// colours are the categories'. Never red or green for amounts.
/// Each pair keeps WCAG contrast: 4.5 for text, 3 for what is not text.
enum Palette {
    /// Cobalt as a fill, under white: the screen's one main action ("Conferma tutti", "Sì, è
    /// giusta", "Salva"), toggles. Never text: on dark it is too dim (`accentText`).
    static let accent = Color(light: 0x2F4BFF, dark: 0x3A55FF)
    /// Cobalt as text, symbol, caret or selection border: links, action icons, the active tab.
    static let accentText = Color(light: 0x2F4BFF, dark: 0xA3B1FF)
    /// The tint of a system calendar, which uses one colour both as text (today, the arrows) and
    /// under white (today picked): readable both ways.
    static let accentCalendar = Color(light: 0x2F4BFF, dark: 0x6A7EFF)
    /// Cobalt-soft: quiet chips and charts' resting bars.
    static let accentSoft = Color(light: 0xD6DDFF, dark: 0x25307A)
    /// Cobalt as a large surface: the month's floor and the few cobalt cards. A slight diagonal
    /// gradient of the accent, the same in both themes.
    static var accentGradient: LinearGradient {
        LinearGradient(
            colors: [accentTop, Color(hex: 0x2340F0)],
            startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    /// Where `accentGradient` starts.
    static let accentTop = Color(hex: 0x3D58FF)
    /// The top corner of a hero card (`CardFill.tinted`): a breath of cobalt fading to the surface.
    static let heroTint = Color(light: 0xE2E7FF, dark: 0x232D63)
    static var heroGradient: LinearGradient {
        LinearGradient(
            colors: [heroTint, surface], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    /// Text and icons on the accent and on the slab.
    static let onAccent = Color.white

    /// Tangerine: attention only. "Da vedere", badges, warnings. Also the mascot.
    static let attention = Color(hex: 0xFF7A1A)
    /// A warning card is the surface with this faint orange, never full orange.
    static let attentionTint = Color(light: 0xFFF1E5, dark: 0x33231B)

    /// Lime: positive only. "Saldato", progress, success banners, the happy ending's button.
    static let positive = Color(hex: 0xC6F432)
    /// Behind an amount coming in, with `onPositiveTint`: full lime on light, a faint one on dark.
    static let positiveTint = Color(light: 0xC6F432, dark: 0xC6F432, darkOpacity: 0.16)
    static let onPositiveTint = Color(light: 0x111111, dark: 0xD4F26B)

    /// A selected filter or choice, and "Sì" inside a card: ink as a fill (light on dark).
    static let selection = Color(light: 0x111111, dark: 0xF3F5FC)
    /// Text and symbols on `selection`.
    static let onSelection = Color(light: 0xFFFFFF, dark: 0x0B0F1E)

    /// Text on full lime or tangerine, and the outline of the drawings: dark in both themes.
    static let onBright = Color(hex: 0x111111)

    /// Dark orange: only the text of an action that takes something away ("Esci", "Scollega").
    /// Not red: red never appears, not even for danger.
    static let destructive = Color(light: 0xC2410C, dark: 0xFF9A5C)

    /// Satispay's own red, only on its account badge (as in the mockup). Banks show their app's
    /// icon, or a slab with their initial (`BankMark`): no other brand colour is made up.
    static let satispay = Color(hex: 0xFF3D3D)

    /// Behind every screen: cool white, or night blue.
    static let background = Color(light: 0xF5F6FA, dark: 0x0B0F1E)
    /// Cards, inputs, sheets' rows.
    static let surface = Color(light: 0xFFFFFF, dark: 0x151B30)
    /// What stands out on a `fill` track: the segmented control's thumb.
    static let raised = Color(light: 0xFFFFFF, dark: 0x333C5E)
    /// A solid block under white text: the toast, the offline banner, a bank's mark.
    static let slab = Color(light: 0x111111, dark: 0x333C5E)
    /// Text.
    static let ink = Color(light: 0x111111, dark: 0xF3F5FC)
    /// Secondary text.
    static let muted = Color(light: 0x5E6574, dark: 0x9AA3BD)
    /// No category: a transfer, a movement still to classify. Under ink, like the categories' tones.
    static let neutral = Color(hex: 0xC9CEDB)
    /// What stands on a category's upper floor: a round badge, the resting columns.
    static let onFloor = Color(
        light: 0xFFFFFF, lightOpacity: 0.5, dark: 0xFFFFFF, darkOpacity: 0.16)
    /// `neutral` as an upper floor.
    static let neutralFloor = Color(light: 0xC9CEDB, dark: 0x2A3146)

    /// The yes of a list row (✓ in the weekly ritual), and its symbol: a faint lime.
    static let positiveSoft = Color(light: 0xE9F9B8, dark: 0x33420F)
    static let onPositiveSoft = Color(light: 0x111111, dark: 0xD4F26B)

    /// Ghost buttons, chips, the segmented control's track.
    static let fill = Color(
        light: 0x111111, lightOpacity: 0.06, dark: 0xFFFFFF, darkOpacity: 0.09)
    /// Separators between rows.
    static let hairline = Color(
        light: 0x111111, lightOpacity: 0.06, dark: 0xFFFFFF, darkOpacity: 0.08)

    /// Shadows stay dark in both themes (ink turns light).
    static let shadow = Color(light: 0x111111, dark: 0x000000)
}

/// The categories' colours: full, soft tones under ink symbols, the same in light and dark. In
/// badges, charts, the mosaic, and on the upper floor of a category's page.
/// On white they are too light to be told apart by colour alone: a tone always comes with its
/// symbol or its name.
/// The case names are older than the tones ("cobalt" is now a sky blue): they are synced
/// (`name`), so they stay.
enum CategoryPastel: CaseIterable {
    case cobalt, peach, lime, butter, mint, lilac, rose

    var color: Color {
        switch self {
        case .cobalt: Color(hex: 0x8FC3FF)
        case .peach: Color(hex: 0xFF9C96)
        case .lime: Color(hex: 0x8ADBA4)
        case .butter: Color(hex: 0xFFD24A)
        case .mint: Color(hex: 0x7FDCD0)
        case .lilac: Color(hex: 0xBBA2FF)
        case .rose: Color(hex: 0xFF9EC2)
        }
    }

    /// As an upper floor, under `Palette.ink`: the tone itself, or a deep shade of it on dark,
    /// where a full screen of it would dazzle.
    var floor: Color {
        switch self {
        case .cobalt: Color(light: 0x8FC3FF, dark: 0x16324F)
        case .peach: Color(light: 0xFF9C96, dark: 0x5A2431)
        case .lime: Color(light: 0x8ADBA4, dark: 0x14402A)
        case .butter: Color(light: 0xFFD24A, dark: 0x43340B)
        case .mint: Color(light: 0x7FDCD0, dark: 0x0F3F3C)
        case .lilac: Color(light: 0xBBA2FF, dark: 0x32245C)
        case .rose: Color(light: 0xFF9EC2, dark: 0x4B1F33)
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

    /// A pair that follows the system theme. The system asks for the colour again each time the
    /// theme changes, so it can sit in a `static let`.
    init(
        light: UInt32, lightOpacity: Double = 1, dark: UInt32, darkOpacity: Double = 1
    ) {
        let lightColor = Color(hex: light, opacity: lightOpacity)
        let darkColor = Color(hex: dark, opacity: darkOpacity)
        #if os(macOS)
            self.init(
                nsColor: NSColor(name: nil) { appearance in
                    let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                    return NSColor(isDark ? darkColor : lightColor)
                })
        #else
            self.init(
                uiColor: UIColor { traits in
                    UIColor(traits.userInterfaceStyle == .dark ? darkColor : lightColor)
                })
        #endif
    }
}
