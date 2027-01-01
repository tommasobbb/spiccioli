import SwiftUI

/// The card on top of a main screen ("Due piani", 2026-12-06): the number on cobalt, the details
/// on white below it: the balance in Tu. The Home has the whole `FloorScreen` instead.
struct HeroCard<Top: View, Bottom: View>: View {
    @ViewBuilder let top: Top
    @ViewBuilder let bottom: Bottom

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
            bottom
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(Palette.ink)
        }
        .background(Palette.surface, in: .rect(cornerRadius: Radius.card))
    }
}

/// A label on the cobalt floor: "Saldo dei conti".
struct HeroLabel: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(AppFont.text(13, weight: .bold, relativeTo: .subheadline))
            .foregroundStyle(Palette.onAccent.opacity(0.78))
    }
}
