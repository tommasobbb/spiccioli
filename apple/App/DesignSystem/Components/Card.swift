import SwiftUI

/// What a card is filled with. Category pastels are never a card's fill.
enum CardFill {
    /// White: almost every card.
    case surface
    /// The accent gradient with white text: the month hero card, a featured event.
    case accent
    /// White tinted faint orange: a warning (bank permission expiring).
    case attention
}

extension View {
    /// A card: radius 22, soft blue-tinted shadow, no border.
    /// `pop` swaps the shadow for the neo-brutal accent (2 pt ink border, 4 pt offset ink shadow):
    /// only the "Chiudi la settimana" card uses it.
    func card(
        _ fill: CardFill = .surface, pop: Bool = false, padding: CGFloat = Spacing.regular
    ) -> some View {
        modifier(CardModifier(fill: fill, pop: pop, padding: padding))
    }

    /// The neo-brutal accent on any shape: a 2 pt ink border and an ink copy of the shape 4 pt
    /// down and right. Reserved for the + button and the "Chiudi la settimana" card.
    func pop<S: InsettableShape>(_ shape: S) -> some View {
        overlay(shape.strokeBorder(Palette.ink, lineWidth: 2))
            .background(shape.fill(Palette.ink).offset(x: 4, y: 4))
    }
}

private struct CardModifier: ViewModifier {
    let fill: CardFill
    let pop: Bool
    let padding: CGFloat

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.card) }

    func body(content: Content) -> some View {
        let filled =
            content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(fill == .accent ? Palette.onAccent : Palette.ink)
            .background { background }
        if pop {
            filled.pop(shape)
        } else {
            filled.softShadow()
        }
    }

    @ViewBuilder private var background: some View {
        switch fill {
        case .surface: shape.fill(Palette.surface)
        case .accent: shape.fill(Palette.accentGradient)
        case .attention: shape.fill(Palette.attentionTint)
        }
    }
}
