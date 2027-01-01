import SwiftUI

/// What the upper floor of a `FloorScreen` is painted with: it says what the screen is about.
enum Floor: Hashable {
    /// Cobalt under white text: my month, my money. The Home, the balance.
    case month
    /// A category's colour: its page, or a movement of that category to look at.
    case category(CategoryLook)
    /// The screens' background: a list (Movimenti), nothing waiting.
    case plain

    var fill: AnyShapeStyle {
        switch self {
        case .month: AnyShapeStyle(Palette.accentGradient)
        case .category(let look): AnyShapeStyle(look.floor)
        case .plain: AnyShapeStyle(Palette.background)
        }
    }

    /// The bar once the sheet has covered the floor: its colour at the top of the screen.
    var bar: Color {
        switch self {
        case .month: Palette.accentTop
        case .category(let look): look.floor
        case .plain: Palette.background
        }
    }

    /// Text on this floor (`.primary` inside it).
    var text: Color {
        self == .month ? Palette.onAccent : Palette.ink
    }

    /// The quieter text on this floor (`.secondary` inside it).
    var secondaryText: Color {
        switch self {
        case .month: Palette.onAccent.opacity(0.78)
        case .category: Palette.ink.opacity(0.72)
        case .plain: Palette.muted
        }
    }

    /// The bar over the floor: always light text on cobalt, else as the system theme says.
    var barScheme: ColorScheme? {
        self == .month ? .dark : nil
    }
}
