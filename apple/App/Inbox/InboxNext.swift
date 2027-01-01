import SpiccioliCore
import SwiftUI

// The rows of "Poi", the Inbox's sheet: what comes after the thing on top. A tap brings it up.

/// "Ricarica Telefono, Bollette · 21 dic".
struct InboxNextMovement: View {
    let block: MovementBlock
    let categories: CategoriesModel

    private var movement: Movement { block.movement }

    /// Why it is back comes first: a long line may be cut.
    private var notes: String {
        [
            block.reviewReason.map(\.short),
            categories.meaning(of: block.splits) ?? "Da classificare",
            movement.date.startOfDay().formatted(.dateTime.day().month(.abbreviated)),
            movement.status == .pending ? "In attesa" : nil,
        ]
        .compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        MovementRowContent(
            look: categories.look(of: block.splits), title: movement.displayTitle, notes: notes,
            amount: movement.amount,
            isTransfer: block.splits.count == 1 && block.splits.first?.kind == .transfer)
    }
}

/// "È un giroconto?, 28 dic · Conto corrente e Conto risparmio".
struct InboxNextSuggestion: View {
    let words: SuggestionWords

    var body: some View {
        if let amount = words.amount {
            MovementRowContent(
                look: words.look, title: words.shortQuestion, notes: words.notes,
                amount: amount, isTransfer: true)
        }
    }
}

/// Holding a movement down, on top or in "Poi".
struct InboxMovementMenu: View {
    let pickCategory: (() -> Void)?
    let confirm: () -> Void

    var body: some View {
        Button("Conferma", systemImage: "checkmark", action: confirm)
        if let pickCategory {
            Button("Cambia categoria", systemImage: "folder", action: pickCategory)
        }
    }
}
