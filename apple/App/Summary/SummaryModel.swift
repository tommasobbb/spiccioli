import Foundation
import Observation
import SpiccioliCore

/// State of the Riepilogo tab: which month I am looking at. The numbers are computed by the
/// Core from the movements the app already follows, so they change with every pull and edit.
@Observable @MainActor
final class SummaryModel {
    var month = CalendarMonth(containing: CalendarDay(Date()))
    private let movements: MovementsModel
    private let categories: CategoriesModel
    private let accounts: AccountsModel

    init(movements: MovementsModel, categories: CategoriesModel, accounts: AccountsModel) {
        self.movements = movements
        self.categories = categories
        self.accounts = accounts
    }

    private var baseCurrency: String { accounts.baseCurrency }

    var summary: SpendingSummary {
        Summary.spending(
            of: movements.blocks, in: month, categories: categories.tree,
            baseCurrency: baseCurrency, untrackedCash: accounts.untrackedCash)
    }

    /// The movements behind a category of the summary, with how much counts there.
    func lines(of categoryID: UUID?) -> [SummaryLine] {
        Summary.lines(
            of: movements.blocks, in: month, categoryID: categoryID, categories: categories.tree,
            baseCurrency: baseCurrency, untrackedCash: accounts.untrackedCash)
    }

    /// The withdrawals behind the "Contanti" line (cash I don't follow).
    var cashLines: [SummaryLine] {
        Summary.cashLines(
            of: movements.blocks, in: month, untrackedCash: accounts.untrackedCash,
            baseCurrency: baseCurrency)
    }

    /// The category's total this month, or nil when nothing was spent there.
    func total(of categoryID: UUID?) -> CategoryTotal? {
        let expenses = summary.expenses
        return expenses.first { $0.categoryID == categoryID }
            ?? expenses.flatMap(\.children).first { $0.categoryID == categoryID }
    }

    func name(of categoryID: UUID?) -> String {
        guard let categoryID else { return "Senza categoria" }
        return categories.category(id: categoryID)?.displayName ?? "Categoria"
    }

    /// "novembre 2026".
    var monthName: String { month.displayName }

    /// The future has no spending yet: no going past this month.
    var isCurrentMonth: Bool { month >= CalendarMonth(containing: CalendarDay(Date())) }
}

extension CalendarMonth {
    /// "novembre 2026".
    var displayName: String {
        firstDay.startOfDay().formatted(.dateTime.month(.wide).year())
    }
}
