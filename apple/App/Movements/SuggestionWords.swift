import SpiccioliCore
import SwiftUI

/// What a suggestion says, in words: its question, what a yes does, the movements it is about.
@MainActor
struct SuggestionWords {
    let suggestion: Suggestion
    /// The movements it is about (for a refund, the one with the expense split).
    let pair: [MovementBlock]
    private let model: MovementsModel
    private let accounts: AccountsModel

    init(_ suggestion: Suggestion, model: MovementsModel, accounts: AccountsModel) {
        self.suggestion = suggestion
        self.model = model
        self.accounts = accounts
        pair = model.blocks(of: suggestion)
    }

    var question: String {
        switch suggestion.kind {
        case .merge:
            return "Stesso pagamento?"
        case .transfer:
            let names = accountNames
            return names.count == 2
                ? "Giroconto tra \(names[0]) e \(names[1])?" : "Giroconto tra i tuoi conti?"
        case .funding:
            // The card's row and the shop's on the wallet: the pair shows both amounts.
            let wallet = pair.lazy.compactMap { accounts.account(id: $0.movement.accountID) }
                .first(where: \.isFedWallet)
            return "Pagato con \(wallet?.displayName ?? "PayPal")?"
        case .refund:
            return "Rimborso di questa spesa?"
        case .event:
            return "Fa parte dell'evento?"  // asked in the event's detail, not here
        case .trip:
            return "Un viaggio?"  // asked in the summary, not here
        }
    }

    /// What "Sì" says it will do.
    var yes: String {
        switch suggestion.kind {
        case .merge: "Sì, uniscili"
        case .transfer: "Sì, è un giroconto"
        case .refund: "Sì, è un rimborso"
        case .funding, .event, .trip: "Sì"
        }
    }

    /// One line on what saying yes means, where it is not obvious from the question.
    var explanation: String? {
        switch suggestion.kind {
        case .merge: "Li unisco in un solo movimento."
        case .transfer: "Non conta come spesa."
        case .funding, .refund, .event, .trip: nil
        }
    }

    /// Grey: a question is about no category yet.
    var look: CategoryLook {
        switch suggestion.kind {
        case .merge: CategoryLook(neutral: "arrow.triangle.merge")
        case .refund: CategoryLook(neutral: "arrow.uturn.backward")
        case .transfer, .funding, .event, .trip: .transfer
        }
    }

    // MARK: In a row

    /// The question in a few words: the names are in `notes`.
    var shortQuestion: String {
        switch suggestion.kind {
        case .transfer: "È un giroconto?"
        case .refund: "È un rimborso?"
        case .merge, .funding, .event, .trip: question
        }
    }

    /// "28 dic · Conto corrente e Revolut" for a transfer, else the day and the movements' names
    /// ("Bar Mario"). The day first: three top-ups of the same account differ only by that.
    var notes: String {
        let names = suggestion.kind == .transfer ? accountNames : pair.map(\.movement.displayTitle)
        let different = names.enumerated().filter { names.firstIndex(of: $1) == $0 }.map(\.element)
        return [pair.first.map(Self.day(of:)), SyncNoticesView.list(different)]
            .compactMap { $0 }.joined(separator: " · ")
    }

    /// How much it is about, without a sign: the money that came in when there is some, else
    /// the bank's figure (one I typed may be rounded).
    var amount: Money? {
        let one =
            pair.first { !$0.movement.amount.isNegative }
            ?? pair.first { $0.movement.sourceRecordID != nil } ?? pair.first
        return one.map { $0.movement.amount.isNegative ? -$0.movement.amount : $0.movement.amount }
    }

    // MARK: Its movements

    /// "Segnato a mano · Bar · 20 nov", "Banca · BAR MARIO SRL · 21 nov".
    func line(for block: MovementBlock) -> String {
        let movement = block.movement
        let origin =
            movement.sourceRecordID == nil
            ? "Segnato a mano" : accounts.account(id: movement.accountID)?.displayName ?? "Banca"
        return [origin, movement.displayTitle, Self.day(of: block)].joined(separator: " · ")
    }

    /// What an advance still waits for, on the expense a refund may pay back.
    func stillExpected(in block: MovementBlock) -> Money? {
        model.stillExpected(for: suggestion, in: block)
    }

    /// "20 nov".
    private static func day(of block: MovementBlock) -> String {
        block.movement.date.startOfDay().formatted(.dateTime.day().month(.abbreviated))
    }

    private var accountNames: [String] {
        pair.compactMap { accounts.account(id: $0.movement.accountID)?.displayName }
    }
}
