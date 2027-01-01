import Foundation

// Events (Eventi): a trip or a project, and what it cost me. The total counts my share, with
// the same accounting as the summary (`Tally`): a 100 € dinner divided by 4 counts 25 €, a
// refund matched to an expense of the event lowers it wherever the refund is, a refund in the
// event that pays nothing back lowers it directly (data model, case 8). Unlike the summary, an
// expense on cash I don't follow counts: the event is where it went, the withdrawal says only
// that I took cash out. The event's dates are not a filter: every split in it counts, on any day.

public enum Events {
    /// What `event` cost me, from every block I have (a refund matched to one of its expenses
    /// may be outside the event, outside its dates, and before `window`), counting only the
    /// movements paid from the window's start.
    public static func summary(
        of event: Event, blocks: [MovementBlock], categories: CategoryTree, baseCurrency: String,
        window: TrackingWindow = .always
    ) -> EventSummary {
        let live = window.shown(blocks.filter { $0.movement.mergedInto == nil })
        let tally = Tally(of: live, advances: Advances(blocks), categories: categories) {
            _, split in split.eventID == event.id
        }
        // An expense where more came back than I paid lowers the event too.
        let total = tally.spentTotal.total - tally.income.total
        return EventSummary(
            event: event, total: try! Money(total, currency: baseCurrency),
            expenses: tally.expenses(baseCurrency: baseCurrency),
            lines: tally.lines(baseCurrency: baseCurrency), isProvisional: tally.isProvisional)
    }

    /// The order of the list: events still going on first, the most recent start first, then
    /// those without dates by name; archived ones at the bottom, in the same order.
    public static func sorted(_ events: [Event]) -> [Event] {
        events.sorted { a, b in
            if a.isArchived != b.isArchived { return !a.isArchived }
            switch (a.startDate, b.startDate) {
            case (let x?, let y?) where x != y: return x > y
            case (.some, nil): return true
            case (nil, .some): return false
            default:
                return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
        }
    }

    /// The events a split can be put in: not archived, in the order of the list.
    public static func choosable(_ events: [Event]) -> [Event] {
        sorted(events.filter { !$0.isArchived })
    }
}

/// What an event cost me, in the base currency. Spending is positive ("Amsterdam: 330 €").
public struct EventSummary: Hashable, Sendable {
    public let event: Event
    /// My share of everything in the event.
    public let total: Money
    /// One per top-level category, largest first, each with its subcategories.
    public let expenses: [CategoryTotal]
    /// The movements in the event, each with how much it counts (my share), newest first.
    public let lines: [SummaryLine]
    /// Some spending is an open "I don't know yet": the total may still change.
    public let isProvisional: Bool
}
