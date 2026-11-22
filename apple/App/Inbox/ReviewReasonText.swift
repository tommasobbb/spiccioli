import Foundation
import SpiccioliCore

extension ReviewReason {
    /// In a row: why it is back in the Inbox, in a few words.
    var short: String {
        switch self {
        case .amountChanged: "Da rivedere: importo cambiato"
        }
    }

    /// In the detail: what happened and what to check.
    @MainActor
    func explanation(categories: CategoriesModel) -> String {
        switch self {
        case .amountChanged(let split):
            let name = categories.category(id: split.categoryID)?.displayName ?? split.kind.label
            let amount = split.amount.amount.formatted(.currency(code: split.amount.currency))
            return
                "L'importo è cambiato: la differenza è finita su «\(name)» (ora \(amount)). Controlla come è diviso."
        }
    }
}
