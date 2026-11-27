import SwiftUI

/// How a category looks: a tint (a category pastel, or grey for a transfer) and an SF Symbol.
struct CategoryLook: Hashable {
    let tint: Color
    let symbol: String
    /// The symbol's colour: ink on a pastel, white on a brand's own colour (Satispay).
    var symbolColor = Palette.ink

    init(_ pastel: CategoryPastel, _ symbol: String) {
        tint = pastel.color
        self.symbol = symbol
    }

    init(tint: Color, symbol: String, symbolColor: Color = Palette.ink) {
        self.tint = tint
        self.symbol = symbol
        self.symbolColor = symbolColor
    }

    /// Not a category: a transfer between my accounts, or a movement not classified yet.
    static let transfer = CategoryLook(tint: Palette.fill, symbol: "arrow.left.arrow.right")
    static let unclassified = CategoryLook(tint: Palette.fill, symbol: "questionmark")
}

/// A rounded square in the category's pastel with its symbol in ink. Same look everywhere: lists,
/// charts, the category picker.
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
            .background(look.tint, in: .rect(cornerRadius: size.radius))
            .accessibilityHidden(true)
    }
}
