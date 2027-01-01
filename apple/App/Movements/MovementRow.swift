import SpiccioliCore
import SwiftUI

/// One movement in a list: title, its account and what it is ("Fineco · Spesa"), amount (and under it, in small, the shop's amount
/// or the value in euro when the money moved in another currency). It reads the models;
/// MovementRowContent draws it. (The Inbox has its own rows: InboxNextMovement.)
struct MovementRow: View {
    let block: MovementBlock
    let categories: CategoriesModel
    let accounts: AccountsModel

    private var movement: Movement { block.movement }

    private var meaning: String? { categories.meaning(of: block.splits) }

    /// The movement's name; without one (a Spesa rapida without "Dove?"), its category.
    private var title: String { movement.name ?? meaning ?? movement.displayTitle }

    private var notes: [String] {
        [
            accounts.account(id: movement.accountID)?.displayName,
            movement.name == nil ? nil : meaning,  // already the title otherwise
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
            title: title,
            notes: notes.joined(separator: " · "),
            amount: movement.amount,
            otherAmounts: movement.otherAmounts,
            isAwaitingRate: movement.isAwaitingRate,
            isUnseen: movement.review != .seen,
            isTransfer: isTransfer)
    }
}
