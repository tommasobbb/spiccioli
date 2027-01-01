import SpiccioliCore
import SwiftUI

/// A movement to look at: ✓ confirms it, the chip changes its category, the rest opens it.
/// In the weekly ritual (the Inbox shows one at a time: InboxTopMovement). It reads the models;
/// InboxRowContent draws it.
struct InboxRow: View {
    let block: MovementBlock
    let model: MovementsModel
    let categories: CategoriesModel
    let accounts: AccountsModel
    /// Opens the category picker; nil hides the chip (no category fits, or the screen has no
    /// picker).
    var onPickCategory: (() -> Void)?

    private var movement: Movement { block.movement }

    /// "Fineco · 26 nov · In attesa · Da rivedere: importo cambiato".
    private var notes: String {
        [
            accounts.account(id: movement.accountID)?.displayName,
            movement.date.startOfDay().formatted(.dateTime.day().month(.abbreviated)),
            movement.status == .pending ? "In attesa" : nil,
            block.reviewReason.map(\.short),
        ]
        .compactMap { $0 }.joined(separator: " · ")
    }

    /// "Spesa?" with what a rule or the bank says, "Scegli" when nothing says it yet.
    private var guess: InboxRowContent.Guess? {
        guard onPickCategory != nil, let split = block.splits.first else { return nil }
        guard let kind = split.kind else { return .choose }
        let name = categories.category(id: split.categoryID)?.displayName ?? Optional(kind).label
        return .suggested("\(name)?", categories.look(of: block.splits))
    }

    var body: some View {
        InboxRowContent(
            look: categories.look(of: block.splits),
            title: movement.displayTitle,
            amount: movement.amount,
            notes: notes,
            isTransfer: block.splits.count == 1 && block.splits.first?.kind == .transfer,
            link: block.id,
            guess: guess,
            onGuess: { onPickCategory?() },
            onConfirm: { model.confirm(block.id) })
    }
}
