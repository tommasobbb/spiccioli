import Foundation
import Observation
import SpiccioliCore

/// State of the weekly ritual (Chiudi la settimana). The steps are computed by the Core from
/// what the app already follows, so a movement confirmed or a suggestion answered leaves its
/// step at once. Only the weeks closed and the weeks without Satispay are stored, on this device
/// (`ClosedWeeks` in UserDefaults); no streak in v1. What the ritual looked like when it opened
/// (its steps, how many things waited) is kept only while it is open, for "3/5" and the end.
@Observable @MainActor
final class WeekReviewModel {
    private let movements: MovementsModel
    private let categories: CategoriesModel
    private let accounts: AccountsModel
    /// The steps there were when the ritual opened: "3/5" counts on them.
    private(set) var plan: [WeekReviewStep.Kind] = []
    private var openAtStart = 0
    private var closedWeeks: ClosedWeeks
    private let defaults: UserDefaults
    private static let closedWeeksKey = "weekReview.closedWeeks"

    init(
        movements: MovementsModel, categories: CategoriesModel, accounts: AccountsModel,
        defaults: UserDefaults = .standard
    ) {
        self.movements = movements
        self.categories = categories
        self.accounts = accounts
        self.defaults = defaults
        closedWeeks =
            defaults.data(forKey: Self.closedWeeksKey)
            .flatMap { try? JSONDecoder().decode(ClosedWeeks.self, from: $0) } ?? ClosedWeeks()
    }

    private var today: CalendarDay { CalendarDay(Date()) }

    /// On Sunday the week ending today, otherwise the one that ended last Sunday.
    var week: CalendarWeek { WeekReview.week(toCloseOn: today) }

    var steps: [WeekReviewStep] {
        WeekReview.steps(
            of: movements.blocks, suggestions: movements.suggestions,
            accounts: accounts.accounts, week: week, categories: categories.tree,
            baseCurrency: accounts.baseCurrency, window: movements.window,
            withoutSatispay: closedWeeks.isWithoutSatispay(week))
    }

    /// I reached "Settimana chiusa!" for this week.
    var isClosed: Bool { closedWeeks.isClosed(week) }

    var isProminent: Bool { WeekReview.isProminent(on: today, steps: steps, closed: isClosed) }

    /// The steps with something to do (the summary and the end are not to do); none once the
    /// week is closed.
    var pendingCount: Int {
        guard !isClosed else { return 0 }
        return steps.filter { [.inbox, .suggestions, .satispay, .openDebts].contains($0.kind) }
            .count
    }

    /// "Settimana chiusa!": Home stops asking until the next week.
    func close() {
        closedWeeks.close(week)
        save()
    }

    /// "Non l'ho usato": the Satispay step is not asked again this week.
    func markWithoutSatispay() {
        closedWeeks.markWithoutSatispay(week)
        save()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(closedWeeks) else { return }
        defaults.set(data, forKey: Self.closedWeeksKey)
    }

    /// The ritual opens: remember its steps and what waits.
    func start() {
        let steps = steps
        plan = steps.map(\.kind)
        openAtStart = WeekReview.openItems(in: steps)
    }

    /// "3/5" for `kind`.
    func progress(of kind: WeekReviewStep.Kind) -> (number: Int, total: Int) {
        WeekReview.position(of: kind, in: plan)
    }

    /// How many movements and suggestions I settled since the ritual opened.
    var handledCount: Int { max(0, openAtStart - WeekReview.openItems(in: steps)) }

    /// "domenica 16 novembre": the last day Satispay movements arrived.
    var lastSatispayImport: String? {
        WeekReview.lastSatispayArrival(in: movements.blocks, accounts: accounts.accounts)?
            .startOfDay().formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    /// "Conferma tutti": yes to every suggestion still open (one may have gone with another's
    /// merge).
    func acceptAll(_ suggestions: [Suggestion]) {
        for suggestion in suggestions where movements.suggestions.contains(suggestion) {
            movements.accept(suggestion)
        }
    }

    /// "domenica 23".
    var sundayName: String {
        week.sunday.startOfDay().formatted(.dateTime.weekday(.wide).day())
    }

    /// The days of the week's chart, Monday first.
    static let dayLabels = ["L", "M", "M", "G", "V", "S", "D"]

    /// Spent this week minus the week before; nil when the week before had nothing to compare.
    func change(of spending: WeekSpending) -> Money? {
        guard spending.previousExpenses.amount != 0 else { return nil }
        return try? spending.summary.totalExpenses.subtracting(spending.previousExpenses)
    }

    /// What they owe me where I know how much, all together ("Ti devono 75,00 €"); nil when
    /// I know no amount yet.
    func owed(_ debts: [OpenDebt]) -> Money? {
        let total = debts.map(\.missing.amount).reduce(0, +)
        guard total > 0, let currency = debts.first?.missing.currency else { return nil }
        return try? Money(total, currency: currency)
    }

    /// The title of the oldest expense they owe me on.
    func title(of movementID: UUID) -> String? {
        block(movementID)?.movement.displayTitle
    }

    /// The step to show for `kind`: that one, or the next one still there (a step that
    /// emptied while I was on it leaves).
    func step(from kind: WeekReviewStep.Kind) -> WeekReviewStep {
        let order = WeekReviewStep.Kind.allCases
        let start = order.firstIndex(of: kind) ?? 0
        return steps.first { order.firstIndex(of: $0.kind)! >= start } ?? .done
    }

    /// The kind after `kind`, among the steps there are now.
    func next(after kind: WeekReviewStep.Kind) -> WeekReviewStep.Kind {
        let order = WeekReviewStep.Kind.allCases
        let start = order.firstIndex(of: kind) ?? 0
        return steps.first { order.firstIndex(of: $0.kind)! > start }?.kind ?? .done
    }

    /// "16–22 novembre".
    var weekName: String {
        let format = Date.FormatStyle.dateTime.day().month(.wide)
        let monday = week.monday.startOfDay()
        let sunday = week.sunday.startOfDay()
        return week.monday.month == week.sunday.month
            ? "\(week.monday.day)–\(sunday.formatted(format))"
            : "\(monday.formatted(format)) – \(sunday.formatted(format))"
    }

    func name(of personID: UUID?) -> String {
        guard let personID else { return "Altri, senza nome" }
        return movements.person(personID)?.name ?? "Qualcuno"
    }

    func categoryName(of categoryID: UUID?) -> String {
        guard let categoryID else { return "Senza categoria" }
        return categories.category(id: categoryID)?.displayName ?? "Categoria"
    }

    func block(_ id: UUID) -> MovementBlock? {
        movements.blocks.first { $0.id == id }
    }
}
