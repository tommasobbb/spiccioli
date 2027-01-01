import SwiftUI

/// How a category looks: a colour (a category's tone, or grey when there is none) and an SF
/// Symbol.
struct CategoryLook: Hashable {
    /// Behind the symbol, and in charts.
    let color: Color
    /// As the upper floor of its page.
    let floor: Color
    let symbol: String
    /// Ink on a tone, white on a brand's colour (Satispay).
    let symbolColor: Color

    init(_ pastel: CategoryPastel, _ symbol: String) {
        color = pastel.color
        floor = pastel.floor
        symbolColor = Palette.onBright
        self.symbol = symbol
    }

    /// Not a category's colour: a brand's.
    init(tint: Color, symbol: String, symbolColor: Color) {
        color = tint
        floor = tint
        self.symbol = symbol
        self.symbolColor = symbolColor
    }

    /// Grey: no category.
    init(neutral symbol: String) {
        color = Palette.neutral
        floor = Palette.neutralFloor
        symbolColor = Palette.onBright
        self.symbol = symbol
    }

    /// A transfer between my accounts, or a movement not classified yet.
    static let transfer = CategoryLook(neutral: "arrow.left.arrow.right")
    static let unclassified = CategoryLook(neutral: "questionmark")
}

/// A disc in the category's colour with its symbol. Same look everywhere: lists, the category
/// picker.
struct CategoryBadge: View {
    enum Size {
        /// `medium` is as wide as an `ActionIcon`: in one sheet their rows line up.
        case small, medium, regular, large

        var side: CGFloat {
            switch self {
            case .small: 32
            case .medium: 38
            case .regular: 42
            case .large: 60
            }
        }

        var icon: CGFloat {
            switch self {
            case .small: 15
            case .medium: 17
            case .regular: 18
            case .large: 26
            }
        }
    }

    let look: CategoryLook
    var size = Size.regular

    var body: some View {
        Image(systemName: look.symbol)
            .font(.system(size: size.icon, weight: .semibold))
            .foregroundStyle(look.symbolColor)
            .frame(width: size.side, height: size.side)
            .background(look.color, in: .circle)
            .accessibilityHidden(true)
    }
}

/// The category's symbol on an upper floor of its own colour.
struct FloorBadge: View {
    let symbol: String
    var side: CGFloat = 52

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: side * 0.42, weight: .semibold))
            .frame(width: side, height: side)
            .background(Palette.onFloor, in: .circle)
            .accessibilityHidden(true)
    }
}
