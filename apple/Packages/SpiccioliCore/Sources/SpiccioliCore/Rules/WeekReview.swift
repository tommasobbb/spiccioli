import Foundation

// The weekly ritual (Chiudi la settimana): a few steps to close a week, each left out when there
// is nothing to do. It only reads: every step leads to what already exists (the Inbox, the
// suggestions, the Satispay import, the advances, the summary).
// - The week runs Monday to Sunday and counts payment days, like the summary counts months
//   (decision log). On Sunday I close the week ending today; from Monday to Saturday, the one
//   that ended last Sunday.
// - Inbox: what is still to look at up to that Sunday, older weeks too, so nothing stays behind.
// - Satispay: asked unless a Satispay movement arrived from the server since the week's Monday
//   (an import on Monday brings last week's payments). An import that only changed movements
//   already there does not count: it is a hint, not a record.
// - Open debts: every open advance, whatever its week (`Advances.openDebts`).
// - Summary: the week's spending, counted like the monthly one (`Summary`).
// No streak and no reminders yet (v2): nothing remembers that a week was closed.

public enum WeekReview {
    /// The week to close on `today`.
    public static func week(toCloseOn today: CalendarDay) -> CalendarWeek {
        let week = CalendarWeek(containing: today)
        return today == week.sunday ? week : week.previous
    }

    /// The steps to close `week`, the empty ones left out; the last is always `.done`.
    /// `suggestions` are the open ones (`Suggestions.suggestions`); `calendar` says on which day
    /// a movement arrived.
    public static func steps(
        of blocks: [MovementBlock], suggestions: [Suggestion], accounts: [Account],
        week: CalendarWeek, categories: CategoryTree, baseCurrency: String,
        calendar: Calendar = .current
    ) -> [WeekReviewStep] {
        var steps: [WeekReviewStep] = []
        let inbox = Inbox.movements(in: blocks).filter { $0.movement.date <= week.sunday }
        if !inbox.isEmpty { steps.append(.inbox(inbox)) }
        if !suggestions.isEmpty { steps.append(.suggestions(suggestions)) }
        if !satispayArrived(since: week.monday, in: blocks, accounts: accounts, calendar: calendar)
        {
            steps.append(.satispay)
        }
        let debts = Advances(blocks).openDebts(baseCurrency: baseCurrency)
        if !debts.isEmpty { steps.append(.openDebts(debts)) }
        let summary = Summary.spending(
            of: blocks, during: week.days, categories: categories, baseCurrency: baseCurrency,
            untrackedCash: Set(accounts.filter(\.isUntrackedCash).map(\.id)))
        if !summary.isEmpty { steps.append(.summary(summary)) }
        steps.append(.done)
        return steps
    }

    /// Whether to put the ritual forward: on Sunday and Monday, or while movements or
    /// suggestions wait.
    public static func isProminent(on today: CalendarDay, steps: [WeekReviewStep]) -> Bool {
        today.weekday == 7 || today.weekday == 1
            || steps.contains { $0.kind == .inbox || $0.kind == .suggestions }
    }

    private static func satispayArrived(
        since monday: CalendarDay, in blocks: [MovementBlock], accounts: [Account],
        calendar: Calendar
    ) -> Bool {
        let satispay = Set(accounts.filter { $0.type == .satispay }.map(\.id))
        return blocks.contains { block in
            block.movement.origin == .source && satispay.contains(block.movement.accountID)
                && CalendarDay(block.movement.createdAt, calendar: calendar) >= monday
        }
    }
}

/// One step of closing a week, with what it shows.
public enum WeekReviewStep: Hashable, Sendable {
    /// Movements still to look at, in the Inbox's order.
    case inbox([MovementBlock])
    /// Open suggestions: merges, transfers, refunds.
    case suggestions([Suggestion])
    /// "Did you import Satispay this week?"
    case satispay
    /// Who still owes me, oldest first.
    case openDebts([OpenDebt])
    /// What the week cost.
    case summary(SpendingSummary)
    /// "Week closed".
    case done

    /// The steps' kinds, in their order.
    public enum Kind: Hashable, Sendable, CaseIterable {
        case inbox, suggestions, satispay, openDebts, summary, done
    }

    public var kind: Kind {
        switch self {
        case .inbox: .inbox
        case .suggestions: .suggestions
        case .satispay: .satispay
        case .openDebts: .openDebts
        case .summary: .summary
        case .done: .done
        }
    }
}

extension SpendingSummary {
    /// Nothing went in or out (transfers aside).
    public var isEmpty: Bool {
        expenses.isEmpty && cash.amount == 0 && totalIncome.amount == 0
            && unclassifiedMovements == 0
    }
}
