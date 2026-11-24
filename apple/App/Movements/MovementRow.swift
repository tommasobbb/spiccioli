import SpiccioliCore
import SwiftUI

/// One movement in a list: title, what it is, amount (and under it, in small, the shop's amount
/// or the value in euro when the money moved in another currency). In the Inbox it also says the day (the
/// list is not grouped by day there) and "Da classificare" when nothing says what it is yet.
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

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(movement.displayTitle)
                    .lineLimit(1)
                    .fontWeight(movement.review == .seen ? .regular : .semibold)
                if !notes.isEmpty {
                    Text(notes.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(movement.amount.amount, format: .currency(code: movement.amount.currency))
                    .monospacedDigit()
                    .foregroundStyle(movement.amount.isNegative ? Color.primary : Color.green)
                ForEach(movement.otherAmounts, id: \.currency) { other in
                    MoneyText(money: other).font(.caption).foregroundStyle(.secondary)
                }
                if movement.isAwaitingRate {
                    Text("controvalore in arrivo").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
