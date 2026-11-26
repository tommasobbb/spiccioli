import SpiccioliCore
import SwiftUI

/// One movement in a list: title, what it is, amount (and under it, in small, the shop's amount
/// or the value in euro when the money moved in another currency). In the Inbox it also says the day (the
/// list is not grouped by day there) and "Da classificare" when nothing says what it is yet.
/// It reads the models; MovementRowContent draws it.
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
        MovementRowContent(
            look: categories.look(of: block.splits),
            title: movement.displayTitle,
            notes: notes.joined(separator: " · "),
            amount: movement.amount,
            otherAmounts: movement.otherAmounts,
            isAwaitingRate: movement.isAwaitingRate,
            isUnseen: movement.review != .seen,
            isTransfer: isTransfer)
    }
}
