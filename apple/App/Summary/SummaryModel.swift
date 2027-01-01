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
            mealVouchers: accounts.mealVouchers, window: movements.window)
    }

    /// How much more (positive) or less (negative) I spent than the month before; nil when the
    /// month before has no spending to compare with. This month, still going on, is compared
    /// with the same days of the one before. In euro, not in %: a percentage of almost nothing
    /// says nothing.
    var changeFromPreviousMonth: Money? {
        let before = days(of: month.previous)
        let previous = before.spent(throughDay: comparedDay?.day ?? before.days.count)
        guard previous.amount > 0 else { return nil }
        return try? summary.totalExpenses.subtracting(previous)
    }

    /// The day of the month before this one is compared through: nil for a month that is over,
    /// compared whole, and when the month before is shorter than today's day.
    var comparedDay: CalendarDay? {
        guard isCurrentMonth else { return nil }
        let day = CalendarDay(Date()).day
        return month.previous.allDays.first { $0.day == day }
    }

    /// The month day by day.
    var days: MonthDays { days(of: month) }

    func days(of month: CalendarMonth) -> MonthDays {
        Summary.days(
            of: movements.blocks, in: month, categories: categories.tree,
            baseCurrency: baseCurrency, untrackedCash: accounts.untrackedCash,
            window: movements.window)
    }

    /// The last `count` months up to the current one, or up to the month looked at when it is
    /// further back.
    func months(_ count: Int) -> [MonthTotals] {
        let current = CalendarMonth(containing: CalendarDay(Date()))
        return Summary.months(
            of: movements.blocks, endingIn: current.months(since: month) < count ? current : month,
            months: count, categories: categories.tree, baseCurrency: baseCurrency,
            untrackedCash: accounts.untrackedCash, mealVouchers: accounts.mealVouchers,
            window: movements.window)
    }

    /// The expenses that cost me the most this month.
    func largest(_ count: Int) -> [SummaryLine] {
        Summary.largest(
            count, of: movements.blocks, in: month, categories: categories.tree,
            baseCurrency: baseCurrency, untrackedCash: accounts.untrackedCash,
            window: movements.window)
    }

    /// Where I spent this month, the most first.
    var merchants: [MerchantTotal] {
        Summary.merchants(
            of: movements.blocks, in: month, categories: categories.tree,
            baseCurrency: baseCurrency, untrackedCash: accounts.untrackedCash,
            window: movements.window)
    }

    func hasCategory(_ id: UUID) -> Bool { categories.category(id: id) != nil }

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

    /// "Novembre": the Home's title. Never the year: the bar's buttons need the room.
    var monthTitle: String { month.shortName.prefix(1).uppercased() + month.shortName.dropFirst() }

    /// "novembre", with the year when it is not this one.
    var monthNameInText: String {
        month.firstDay.year == CalendarDay(Date()).year ? month.shortName : monthName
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
