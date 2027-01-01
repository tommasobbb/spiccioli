import SwiftUI

/// What a card is filled with. Category pastels are never a card's fill.
enum CardFill {
    /// White: almost every card.
    case surface
    /// The accent gradient with white text: the week's summary, a featured event. Rare.
    case accent
    /// White with a breath of cobalt in its top corner: a hero card (the month, the balance).
    case tinted
    /// White tinted faint orange: a warning (bank permission expiring).
    case attention
}

extension View {
    /// A card: radius 22, flat, no border. On the sheet of a `FloorScreen`, which is the surface
    /// already, a white card is its content alone: a view used on both kinds of screen fits both.
    func card(_ fill: CardFill = .surface, padding: CGFloat = Spacing.regular) -> some View {
        modifier(CardModifier(fill: fill, padding: padding))
    }
}

extension EnvironmentValues {
    /// Inside the sheet of a `FloorScreen`.
    @Entry var isOnSheet = false
}

private struct CardModifier: ViewModifier {
    let fill: CardFill
    let padding: CGFloat
    @Environment(\.isOnSheet) private var isOnSheet

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.card) }

    func body(content: Content) -> some View {
        let isBare = isOnSheet && fill == .surface
        content
            .padding(isBare ? 0 : padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(fill == .accent ? Palette.onAccent : Palette.ink)
            .background { if !isBare { background } }
    }

    @ViewBuilder private var background: some View {
        switch fill {
        case .surface: shape.fill(Palette.surface)
        case .accent: shape.fill(Palette.accentGradient)
        case .tinted: shape.fill(Palette.heroGradient)
        case .attention: shape.fill(Palette.attentionTint)
        }
    }
}
