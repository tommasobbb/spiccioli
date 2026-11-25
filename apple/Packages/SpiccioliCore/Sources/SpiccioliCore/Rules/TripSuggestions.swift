import Foundation

// Trip suggestions (forse un viaggio): payments in another currency, a few days apart, proposed
// as a new event. Movements carry no country, so "abroad" means "not in the base currency": the
// account is in another currency, or the shop's original amount is. A trip in the euro zone is
// not proposed.
//
// A payment counts when it is money I spent, in no event yet (`EventSuggestions`), and its day is
// not in the days of an event that is going on or has dates: there the event suggestions already
// propose it. Per currency, payments follow one another while at most `maxGap` days pass between
// two of them; a group of at least `minPayments` is proposed. A "no" is one
// `DismissedSuggestion` of kind `trip` per two consecutive payments ("these two are not the same
// trip"), so the group breaks and does not come back, on any device.

public enum TripSuggestions {
    /// The most days between two payments of the same trip.
    public static let maxGap = 2
    /// The fewest payments that make a trip.
    public static let minPayments = 3

    /// The trips to propose, the most recent first.
    public static func candidates(
        in blocks: [MovementBlock], events: [Event], baseCurrency: String,
        dismissed: [DismissedSuggestion], today: CalendarDay
    ) -> [TripProposal] {
        let eventDays = events.compactMap { EventSuggestions.days(of: $0, today: today) }
        let refused = Set(dismissed.filter { $0.kind == .trip }.map(Suggestion.init))
        var byCurrency: [String: [MovementBlock]] = [:]
        for block in blocks where !eventDays.contains(where: { $0.contains(block.movement.date) }) {
            guard isCandidate(block), let currency = foreignCurrency(of: block, base: baseCurrency)
            else { continue }
            byCurrency[currency, default: []].append(block)
        }
        return byCurrency.flatMap { currency, payments in
            groups(of: payments, refused: refused)
                .filter { $0.count >= minPayments }
                .map { TripProposal(currency: currency, payments: $0, baseCurrency: baseCurrency) }
        }
        .sorted { ($0.lastDay, $0.id.uuidString) > ($1.lastDay, $1.id.uuidString) }
    }

    /// The dates of the event a "yes" creates: from the first payment to the last, or open
    /// (going on) when the last one is at most `maxGap` days ago.
    public static func dates(
        of proposal: TripProposal, today: CalendarDay
    ) -> (start: CalendarDay, end: CalendarDay?) {
        let goingOn = proposal.lastDay >= today.adding(days: -maxGap)
        return (proposal.firstDay, goingOn ? nil : proposal.lastDay)
    }

    /// The "no"s to send: one per two consecutive payments.
    public static func dismissals(of proposal: TripProposal) -> [Suggestion] {
        zip(proposal.movementIDs, proposal.movementIDs.dropFirst()).map {
            Suggestion(.trip, $0, $1)
        }
    }

    /// Money I spent, with nothing in an event yet.
    static func isCandidate(_ block: MovementBlock) -> Bool {
        block.movement.amount.isNegative && EventSuggestions.hasFreeExpense(block)
            && !block.splits.contains { $0.eventID != nil }
    }

    /// The shop's currency when it is not the base one, else the account's (from its amount:
    /// a wallet like PayPal has no currency of its own). Nil when both are the base currency.
    static func foreignCurrency(of block: MovementBlock, base: String) -> String? {
        let movement = block.movement
        if let original = movement.originalAmount?.currency, original != base { return original }
        return movement.amount.currency != base ? movement.amount.currency : nil
    }

    /// Payments in one currency cut where more than `maxGap` days pass, or where I said no to
    /// two consecutive ones. Each group in the order of payment.
    private static func groups(
        of payments: [MovementBlock], refused: Set<Suggestion>
    ) -> [[MovementBlock]] {
        let ordered = payments.sorted {
            ($0.movement.date, $0.id.uuidString) < ($1.movement.date, $1.id.uuidString)
        }
        var groups: [[MovementBlock]] = []
        for payment in ordered {
            if let last = groups.last?.last,
                payment.movement.date <= last.movement.date.adding(days: maxGap),
                !refused.contains(Suggestion(.trip, last.id, payment.id))
            {
                groups[groups.count - 1].append(payment)
            } else {
                groups.append([payment])
            }
        }
        return groups
    }
}

/// A group of payments in another currency that may be a trip ("Pagamenti in USD dal 3 al 9
/// marzo · 5 pagamenti · 412 €").
public struct TripProposal: Identifiable, Hashable, Sendable {
    public let currency: String
    public let firstDay: CalendarDay
    public let lastDay: CalendarDay
    /// In the order of payment.
    public let movementIDs: [UUID]
    /// What the payments cost in the base currency, positive.
    public let baseTotal: Money

    /// The first payment's: it stays the same while the trip grows.
    public var id: UUID { movementIDs[0] }

    init(currency: String, payments: [MovementBlock], baseCurrency: String) {
        self.currency = currency
        firstDay = payments[0].movement.date
        lastDay = payments[payments.count - 1].movement.date
        movementIDs = payments.map(\.id)
        let spent = payments.map(\.movement.baseAmount.amount).reduce(0, +)
        baseTotal = try! Money(-spent, currency: baseCurrency)
    }
}
