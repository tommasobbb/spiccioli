import SpiccioliCore
import SwiftUI

/// One movement in a list: title, what it is, amount (and under it, in small, the shop's amount
/// or the value in euro when the money moved in another currency). In the Inbox it also says the day (the
/// list is not grouped by day there) and "Da classificare" when nothing says what it is yet.
/// Design system: category badge, a tangerine dot while not seen, amount in the flow tone.
struct MovementRow: View {
    let block: MovementBlock
    let categories: CategoriesModel
    var inInbox = false

    private var movement: Movement { block.movement }

    /// "Ristoranti e bar", "Giroconto", "Ripartito"; nil while not classified.
    private var meaning: String? {
        guard let split = block.splits.first else { return nil }
        if block.splits.count > 1 { return "Ripartito" }
        return categories.category(id: split.categoryID)?.displayName
            ?? split.kind.map { Optional($0).label }
    }

    private var notes: [String] {
        [
            inInbox
                ? movement.date.startOfDay().formatted(.dateTime.day().month(.abbreviated)) : nil,
            meaning ?? (inInbox ? SplitKind?.none.label : nil),
            movement.status == .pending ? "In attesa" : nil,
            block.reviewReason.map(\.short),
        ].compactMap { $0 }
    }

    private var isTransfer: Bool {
        block.splits.count == 1 && block.splits.first?.kind == .transfer
    }

    var body: some View {
        HStack(spacing: Spacing.medium) {
            CategoryBadge(look: categories.look(of: block.splits))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    if movement.review != .seen { AttentionDot() }
                    Text(movement.displayTitle).typeStyle(.strong).lineLimit(1)
                }
                if !notes.isEmpty {
                    Text(notes.joined(separator: " · ")).typeStyle(.caption).lineLimit(1)
                }
            }
            Spacer(minLength: Spacing.small)
            VStack(alignment: .trailing, spacing: 2) {
                // A transfer is neither spent nor earned: muted, no lime.
                MoneyText(money: movement.amount, tone: isTransfer ? .plain : .flow)
                    .font(AppFont.text(15, weight: isTransfer ? .bold : .regular))
                    .foregroundStyle(isTransfer ? Palette.muted : Palette.ink)
                ForEach(movement.otherAmounts, id: \.currency) { other in
                    MoneyText(money: other).typeStyle(.caption)
                }
                if movement.isAwaitingRate {
                    Text("controvalore in arrivo").typeStyle(.caption)
                }
            }
        }
        .padding(.vertical, 5)
    }
}
