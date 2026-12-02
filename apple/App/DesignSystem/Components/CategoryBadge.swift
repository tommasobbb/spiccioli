import SwiftUI

/// How a category looks: a tint (a category pastel, or grey for a transfer) and an SF Symbol.
struct CategoryLook: Hashable {
    /// Behind the badge's symbol.
    let badge: Color
    /// In charts.
    let color: Color
    let symbol: String
    /// The symbol's colour: the pastel's own, or white on a brand's colour (Satispay).
    let symbolColor: Color

    init(_ pastel: CategoryPastel, _ symbol: String) {
        badge = pastel.badge
        color = pastel.color
        symbolColor = pastel.symbol
        self.symbol = symbol
    }

    init(tint: Color, symbol: String, symbolColor: Color = Palette.ink) {
        badge = tint
        color = tint
        self.symbol = symbol
        self.symbolColor = symbolColor
    }

    /// Not a category: a transfer between my accounts, or a movement not classified yet.
    static let transfer = CategoryLook(tint: Palette.fill, symbol: "arrow.left.arrow.right")
    static let unclassified = CategoryLook(tint: Palette.fill, symbol: "questionmark")
}

/// A rounded square in the category's pastel (a deep shade of it on dark) with its symbol. Same
/// look everywhere: lists, the category picker.
struct CategoryBadge: View {
    enum Size {
        case small, regular, large

        var side: CGFloat {
            switch self {
            case .small: 32
            case .regular: 42
            case .large: 60
            }
        }

        var radius: CGFloat {
            switch self {
            case .small: 10
            case .regular: Radius.badge
            case .large: 18
            }
        }

        var icon: CGFloat {
            switch self {
            case .small: 15
            case .regular: 19
            case .large: 27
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
            .background(look.badge, in: .rect(cornerRadius: size.radius))
            .accessibilityHidden(true)
    }
}
