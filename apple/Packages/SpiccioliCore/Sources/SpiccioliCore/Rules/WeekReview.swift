import Foundation

// The weekly ritual (Chiudi la settimana): a few steps to close a week, each left out when there
// is nothing to do. It only reads: every step leads to what already exists (the Inbox, the
// suggestions, the Satispay import, the advances, the summary).
// - The week runs Monday to Sunday and counts payment days, like the summary counts months
//   (decision log). On Sunday I close the week ending today; from Monday to Saturday, the one
//   that ended last Sunday.
// - The order: Satispay first, since an import brings movements and suggestions the next steps
//   settle; then the suggestions, the Inbox, who owes me, and the summary as the reward.
// - Inbox: what is still to look at up to that Sunday, older weeks too, so nothing stays behind.
// - Satispay: asked unless a Satispay movement arrived from the server since the week's Monday
//   (an import on Monday brings last week's payments), or I said I did not use it that week
//   (`ClosedWeeks`). An import that only changed movements already there does not count: it is a
//   hint, not a record.
// - Open debts: every open advance, whatever its week (`Advances.openDebts`).
// - Summary: the week's spending, counted like the monthly one (`Summary`), day by day and
//   against the week before.
// A closed week (`ClosedWeeks`, on the device) is no longer put forward on the Home.
// No streak and no reminders yet (v2).

public enum WeekReview {
    /// The week to close on `today`.
    public static func week(toCloseOn today: CalendarDay) -> CalendarWeek {
        let week = CalendarWeek(containing: today)
        return today == week.sunday ? week : week.previous
    }

    /// The steps to close `week`, the empty ones left out; the last is always `.done`.
    /// `suggestions` are the open ones (`Suggestions.suggestions`); `calendar` says on which day
    /// a movement arrived. `window`: the Inbox and the spending leave out the movements paid
    /// before its start; who owes me still counts them (a November debt is still open).
    /// `withoutSatispay`: I said I did not use Satispay this week.
    public static func steps(
        of blocks: [MovementBlock], suggestions: [Suggestion], accounts: [Account],
        week: CalendarWeek, categories: CategoryTree, baseCurrency: String,
        calendar: Calendar = .current, window: TrackingWindow = .always,
        withoutSatispay: Bool = false
    ) -> [WeekReviewStep] {
        var steps: [WeekReviewStep] = []
        let lastSatispay = lastSatispayArrival(in: blocks, accounts: accounts, calendar: calendar)
        if !withoutSatispay, (lastSatispay.map { $0 < week.monday }) ?? true {
            steps.append(.satispay)
        }
        if !suggestions.isEmpty { steps.append(.suggestions(suggestions)) }
        let inbox = Inbox.movements(in: window.shown(blocks))
            .filter { $0.movement.date <= week.sunday }
        if !inbox.isEmpty { steps.append(.inbox(inbox)) }
        let debts = Advances(blocks).openDebts(baseCurrency: baseCurrency)
        if !debts.isEmpty { steps.append(.openDebts(debts)) }
        let spending = spending(
            of: blocks, in: week, categories: categories, baseCurrency: baseCurrency,
            untrackedCash: Set(accounts.filter(\.isUntrackedCash).map(\.id)),
            mealVouchers: Set(accounts.filter(\.isMealVouchers).map(\.id)), window: window)
        if !spending.summary.isEmpty { steps.append(.summary(spending)) }
        steps.append(.done)
        return steps
    }

    /// The day the last Satispay movement arrived from the server ("Ultimo import"), nil when
    /// none ever did. A hint, not a record: an import that only changed movements does not show.
    public static func lastSatispayArrival(
        in blocks: [MovementBlock], accounts: [Account], calendar: Calendar = .current
    ) -> CalendarDay? {
        let satispay = Set(accounts.filter { $0.type == .satispay }.map(\.id))
        return
            blocks
            .filter { $0.movement.origin == .source && satispay.contains($0.movement.accountID) }
            .map { CalendarDay($0.movement.createdAt, calendar: calendar) }
            .max()
    }

    /// Where `kind` stands among the steps planned when the ritual opened, the end left out:
    /// "3 of 5". Counted on the plan because a step that empties leaves. A step that was not
    /// planned (a suggestion arrived meanwhile) takes the number of the planned one after it.
    public static func position(
        of kind: WeekReviewStep.Kind, in plan: [WeekReviewStep.Kind]
    ) -> (number: Int, total: Int) {
        let order = WeekReviewStep.Kind.allCases
        let planned = plan.filter { $0 != .done }
        let index = order.firstIndex(of: kind) ?? 0
        let before = planned.filter { (order.firstIndex(of: $0) ?? 0) < index }.count
        let number = kind == .done ? planned.count : before + 1
        return (number, max(planned.count, number))
    }

    /// The things to answer in `steps`: movements to look at and suggestions. Counted when the
    /// ritual opens and at the end, it says how many I settled.
    public static func openItems(in steps: [WeekReviewStep]) -> Int {
        steps.reduce(0) { count, step in
            switch step {
            case .inbox(let blocks): count + blocks.count
            case .suggestions(let suggestions): count + suggestions.count
            default: count
            }
        }
    }

    private static func spending(
        of blocks: [MovementBlock], in week: CalendarWeek, categories: CategoryTree,
        baseCurrency: String, untrackedCash: Set<UUID>, mealVouchers: Set<UUID>,
        window: TrackingWindow
    ) -> WeekSpending {
        func spent(_ days: ClosedRange<CalendarDay>) -> SpendingSummary {
            Summary.spending(
                of: blocks, during: days, categories: categories, baseCurrency: baseCurrency,
                untrackedCash: untrackedCash, mealVouchers: mealVouchers, window: window)
        }
        return WeekSpending(
            summary: spent(week.days),
            days: (0..<7).map { week.monday.adding(days: $0) }.map { spent($0...$0).totalExpenses },
            previousExpenses: spent(week.previous.days).totalExpenses)
    }

    /// Whether to put the ritual forward: on Sunday and Monday, or while movements or
    /// suggestions wait. Never once the week is closed: the Inbox shows what still waits.
    public static func isProminent(
        on today: CalendarDay, steps: [WeekReviewStep], closed: Bool = false
    ) -> Bool {
        guard !closed else { return false }
        return today.weekday == 7 || today.weekday == 1
            || steps.contains { $0.kind == .inbox || $0.kind == .suggestions }
    }
}

/// One step of closing a week, with what it shows.
public enum WeekReviewStep: Hashable, Sendable {
    /// "Did you import Satispay this week?"
    case satispay
    /// Open suggestions: merges, transfers, refunds.
    case suggestions([Suggestion])
    /// Movements still to look at, in the Inbox's order.
    case inbox([MovementBlock])
    /// Who still owes me, oldest first.
    case openDebts([OpenDebt])
    /// What the week cost.
    case summary(WeekSpending)
    /// "Week closed".
    case done

    /// The steps' kinds, in their order.
    public enum Kind: Hashable, Sendable, CaseIterable {
        case satispay, suggestions, inbox, openDebts, summary, done
    }

    public var kind: Kind {
        switch self {
        case .satispay: .satispay
        case .suggestions: .suggestions
        case .inbox: .inbox
        case .openDebts: .openDebts
        case .summary: .summary
        case .done: .done
        }
    }
}

/// What a week cost, for the summary step.
public struct WeekSpending: Hashable, Sendable {
    /// The week, counted like the month (`Summary`).
    public let summary: SpendingSummary
    /// Spent each day, Monday to Sunday: the `totalExpenses` of that day alone.
    public let days: [Money]
    /// Spent the week before ("40 € meno della settimana prima").
    public let previousExpenses: Money

    public init(summary: SpendingSummary, days: [Money], previousExpenses: Money) {
        self.summary = summary
        self.days = days
        self.previousExpenses = previousExpenses
    }
}

extension SpendingSummary {
    /// Nothing went in or out (transfers aside).
    public var isEmpty: Bool {
        expenses.isEmpty && cash.amount == 0 && totalIncome.amount == 0
            && unclassifiedMovements == 0
    }
}
