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
            baseCurrency: baseCurrency, untrackedCash: accounts.untrackedCash,
            window: movements.window)
    }

    /// How much more (positive) or less (negative) I spent than the month before; nil when the
    /// month before has no spending to compare with. In euro, not in %: a percentage of almost
    /// nothing says nothing.
    var changeFromPreviousMonth: Money? {
        let previous = Summary.spending(
            of: movements.blocks, in: month.previous, categories: categories.tree,
            baseCurrency: baseCurrency, untrackedCash: accounts.untrackedCash,
            window: movements.window
        ).totalExpenses
        guard previous.amount > 0 else { return nil }
        return try? summary.totalExpenses.subtracting(previous)
    }

    /// The movements behind a category of the summary, with how much counts there.
    func lines(of categoryID: UUID?) -> [SummaryLine] {
        Summary.lines(
            of: movements.blocks, in: month, categoryID: categoryID, categories: categories.tree,
            baseCurrency: baseCurrency, untrackedCash: accounts.untrackedCash,
            window: movements.window)
    }

    /// The withdrawals behind the "Contanti" line (cash I don't follow).
    var cashLines: [SummaryLine] {
        Summary.cashLines(
            of: movements.blocks, in: month, untrackedCash: accounts.untrackedCash,
            baseCurrency: baseCurrency, window: movements.window)
    }

    /// The category's total this month, or nil when nothing was spent there.
    func total(of categoryID: UUID?) -> CategoryTotal? {
        summary.total(of: categoryID)
    }

    /// The category in the six months up to this one, and the average of the months before.
    func history(of categoryID: UUID?) -> CategoryHistory {
        Summary.history(
            of: movements.blocks, categoryID: categoryID, endingIn: month,
            categories: categories.tree, baseCurrency: baseCurrency,
            untrackedCash: accounts.untrackedCash, window: movements.window)
    }

    func look(of categoryID: UUID?) -> CategoryLook {
        categories.look(of: categoryID) ?? .unclassified
    }

    /// The badge of a movement in a list.
    func look(of block: MovementBlock) -> CategoryLook {
        categories.look(of: block.splits)
    }

    func accountName(of movement: Movement) -> String? {
        accounts.account(id: movement.accountID)?.displayName
    }

    func name(of categoryID: UUID?) -> String {
        guard let categoryID else { return "Senza categoria" }
        return categories.category(id: categoryID)?.displayName ?? "Categoria"
    }

    /// "novembre 2026".
    var monthName: String { month.displayName }

    /// "Novembre": the Home's title. The year only when it is not this one.
    var monthTitle: String {
        let isThisYear = month.firstDay.year == CalendarDay(Date()).year
        let name = isThisYear ? month.shortName : monthName
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    /// "ottobre".
    var previousMonthName: String { month.previous.shortName }

    /// The future has no spending yet: no going past this month.
    var isCurrentMonth: Bool { month >= CalendarMonth(containing: CalendarDay(Date())) }
}

extension CalendarMonth {
    /// "novembre 2026".
    var displayName: String {
        firstDay.startOfDay().formatted(.dateTime.month(.wide).year())
    }

    /// "novembre".
    var shortName: String {
        firstDay.startOfDay().formatted(.dateTime.month(.wide))
    }
}
