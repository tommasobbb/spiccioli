import Foundation
import Observation
import SpiccioliCore

/// State of the weekly ritual (Chiudi la settimana). The steps are computed by the Core from
/// what the app already follows, so a movement confirmed or a suggestion answered leaves its
/// step at once. Nothing is stored: no streak in v1.
@Observable @MainActor
final class WeekReviewModel {
    private let movements: MovementsModel
    private let categories: CategoriesModel
    private let accounts: AccountsModel

    init(movements: MovementsModel, categories: CategoriesModel, accounts: AccountsModel) {
        self.movements = movements
        self.categories = categories
        self.accounts = accounts
    }

    private var today: CalendarDay { CalendarDay(Date()) }

    /// On Sunday the week ending today, otherwise the one that ended last Sunday.
    var week: CalendarWeek { WeekReview.week(toCloseOn: today) }

    var steps: [WeekReviewStep] {
        WeekReview.steps(
            of: movements.blocks, suggestions: movements.suggestions,
            accounts: accounts.accounts, week: week, categories: categories.tree,
            baseCurrency: accounts.baseCurrency)
    }

    var isProminent: Bool { WeekReview.isProminent(on: today, steps: steps) }

    /// The steps with something to do (the summary and the end are not to do).
    var pendingCount: Int {
        steps.filter { [.inbox, .suggestions, .satispay, .openDebts].contains($0.kind) }.count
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
