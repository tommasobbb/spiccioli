import SpiccioliCore
import SwiftUI

/// How a movement row looks, from plain values (MovementRow reads them from the models): category
/// badge, a tangerine dot while not seen, title and notes, the amount in the flow tone (a
/// transfer muted: neither spent nor earned), other currencies in small under it.
struct MovementRowContent: View {
    let look: CategoryLook
    let title: String
    /// "Fineco · Ristoranti e bar"; empty for none.
    var notes = ""
    let amount: Money
    var otherAmounts: [Money] = []
    var isAwaitingRate = false
    var isUnseen = false
    var isTransfer = false

    var body: some View {
        HStack(spacing: Spacing.medium) {
            CategoryBadge(look: look)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    if isUnseen { AttentionDot() }
                    Text(title).typeStyle(.strong).lineLimit(1)
                }
                if !notes.isEmpty {
                    Text(notes).typeStyle(.caption).lineLimit(1)
                }
            }
            Spacer(minLength: Spacing.small)
            VStack(alignment: .trailing, spacing: 2) {
                MoneyText(money: amount, tone: isTransfer ? .plain : .flow)
                    .font(AppFont.text(15, weight: .bold))
                    .foregroundStyle(isTransfer ? Palette.muted : Palette.ink)
                ForEach(otherAmounts, id: \.currency) { other in
                    MoneyText(money: other).typeStyle(.caption)
                }
                if isAwaitingRate {
                    Text("controvalore in arrivo").typeStyle(.caption)
                }
            }
        }
        .padding(.vertical, 5)
    }
}
