import SwiftUI

/// The card on top of a main screen ("Due piani", 2026-12-06): the number on cobalt, the details
/// on white below it. The one place where cobalt is a large surface, as on the icon and the
/// launch screen: the month on the Home, the balance in Tu.
/// `seam` sits on the line between the two floors, at the right (the spicciolo).
struct HeroCard<Top: View, Bottom: View, Seam: View>: View {
    @ViewBuilder let top: Top
    @ViewBuilder let bottom: Bottom
    @ViewBuilder var seam: Seam

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            top
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 22)
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(Palette.onAccent)
                .background(
                    Palette.accentGradient,
                    in: .rect(topLeadingRadius: Radius.card, topTrailingRadius: Radius.card)
                )
                .overlay(alignment: .bottomTrailing) { seam }
                .zIndex(1)  // the seam crosses into the white floor
            bottom
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(Palette.ink)
        }
        .background(Palette.surface, in: .rect(cornerRadius: Radius.card))
        .softShadow()
    }
}

extension HeroCard where Seam == EmptyView {
    init(@ViewBuilder top: () -> Top, @ViewBuilder bottom: () -> Bottom) {
        self.top = top()
        self.bottom = bottom()
        self.seam = EmptyView()
    }
}

/// A label on the cobalt floor: "Speso finora", "giorno 18 di 31".
struct HeroLabel: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(AppFont.text(13, weight: .bold, relativeTo: .subheadline))
            .foregroundStyle(Palette.onAccent.opacity(0.78))
    }
}
