import Foundation

// "Rimborso di questa spesa?": money that came in that looks like the refund of an expense with
// an open advance. Always asked, never matched on its own. The pair is the incoming movement and
// the expense split (not its movement: a movement may be split among several expenses), so the
// "no" names the split and stays the same on every device.
//
// The incoming movement: one split, still classified by the rules (my choices win), matched to
// nothing yet, not a linked transfer. The expense: an open advance, on a day up to the refund's.
// The amount, in the base currency, against what is still missing (expected − refunded):
// - divided by N: k shares (k = 1…N−1), up to what is missing (25, 50, 75 € of 100 € in 4);
// - my part is X: exactly what is missing (the others' shares are unknown, a smaller amount
//   says nothing);
// - don't know yet: up to what I paid minus what came back, within `unknownAdvanceWindow` days
//   of the expense (otherwise every small amount that came in would be asked about).
// A cent of tolerance per share, for the rounding (100 / 3).

extension Suggestions {
    /// How many days after an expense with "I don't know yet" money that came in may be its
    /// refund.
    public static let unknownAdvanceWindow = 30

    static func refunds(in blocks: [MovementBlock]) -> [Suggestion] {
        let expenses = blocks.flatMap { block in
            block.splits.filter(Advances.mayBePaidBack).map { (block.movement, $0) }
        }
        guard !expenses.isEmpty else { return [] }
        let advances = Advances(blocks)
        var found: [Suggestion] = []
        for block in blocks {
            guard let refund = block.suggestableRefund else { continue }
            let amount = Advances.baseAmount(of: refund, in: block.movement)
            for (movement, expense) in expenses
            where advances.mayBeRefund(
                of: expense, in: movement, amount: amount, on: block.movement.date)
            {
                found.append(Suggestion(.refund, block.id, expense.id))
            }
        }
        return found
    }

    /// Yes to a refund: the incoming movement becomes a refund paying back the expense, as much
    /// as it can, in the expense's category, mine, from the person who owes me whose name is in
    /// the counterparty (if just one).
    static func acceptRefund(
        _ suggestion: Suggestion, in blocks: [MovementBlock], people: [Person],
        newID: () -> UUID
    ) -> [Mutation]? {
        guard
            let incoming = blocks.first(where: { $0.id == suggestion.a || $0.id == suggestion.b }),
            let refund = incoming.refundSplit
        else { return nil }
        let expenseSplitID = incoming.id == suggestion.a ? suggestion.b : suggestion.a
        guard
            let expense = blocks.lazy.flatMap(\.splits).first(where: { $0.id == expenseSplitID })
        else { return nil }
        let amount = try! Money(
            Advances.baseAmount(of: refund, in: incoming.movement),
            currency: incoming.movement.baseAmount.currency)
        let advances = Advances(blocks)
        let allocations = advances.proposeAllocations(
            of: amount, refundSplitID: refund.id, to: [expenseSplitID])
        let sender = advances.proposeSender(
            of: incoming.movement, for: [expenseSplitID], people: people)
        guard !allocations.isEmpty,
            let splits = try? incoming.matchingRefund(
                refund.id, to: allocations, categoryID: expense.categoryID, from: sender)
        else { return nil }
        return [
            .replaceSplits(
                id: newID(), movementID: incoming.id, baseSplitsVersion: incoming.splitsVersion,
                splits: splits)
        ]
    }
}

extension Advances {
    /// Whether `amount` (positive, base currency) that came in on `day` looks like a refund of
    /// `expense`: see the rules at the top of this file.
    public func mayBeRefund(
        of expense: Split, in movement: Movement, amount: Decimal, on day: CalendarDay
    ) -> Bool {
        guard Self.mayBePaidBack(expense), let advance = expense.advance, amount > 0,
            movement.date <= day
        else { return false }
        let paid = -Self.baseAmount(of: expense, in: movement)
        let refunded = refunded(expense.id)
        let cent = Decimal(string: "0.01")!
        switch advance.mode {
        case .equalSplit(let parts):
            guard let expected = Self.expected(of: expense, in: movement) else { return false }
            let missing = expected - refunded
            let share = paid / Decimal(parts)
            return amount <= missing + cent
                && (1..<parts).contains { k in
                    abs(amount - share * Decimal(k)) <= cent * Decimal(k)
                }
        case .myPart:
            guard let expected = Self.expected(of: expense, in: movement) else { return false }
            return refunded < expected && amount == expected - refunded
        case .unknown:
            return day.daysApart(from: movement.date) <= Suggestions.unknownAdvanceWindow
                && amount <= paid - refunded
        }
    }

    /// An expense with an advance still open (not closed by hand): it may be waiting for money.
    /// Settled ones are left out by the amount (nothing is missing).
    static func mayBePaidBack(_ split: Split) -> Bool {
        canPayForOthers(split) && split.advance != nil && split.advance?.closedOn == nil
    }
}

extension MovementBlock {
    /// The split to ask about: the only one, still the rules', matched to nothing, on money
    /// that came in and is not a linked transfer.
    var suggestableRefund: Split? {
        guard let split = refundSplit, splits.count == 1, split.classifiedBy == .auto,
            split.allocations.isEmpty, movement.transferWith == nil
        else { return nil }
        return split
    }
}
