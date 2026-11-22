import Foundation

// Advances and refunds (anticipi e rimborsi): how much of what I paid is mine (rule 5).
//
// I paid a 100 € dinner for four. The expense split says what I said (`Advance`); the refunds
// that come back point to it (`RefundAllocation`). My share is computed, never stored:
//
// | the expense            | expected back X | my share       |
// | ---------------------- | --------------- | -------------- |
// | no advance             | —               | A + R          |
// | open, divided by N     | |A|·(N−1)/N     | A + max(X, R)  |
// | open, my part is P     | |A| − P         | A + max(X, R)  |
// | open, don't know yet   | unknown         | A + R, provisional |
// | closed by hand         | —               | A + R          |
//
// A is the expense in the base currency (negative), R what the refunds matched to it pay back
// (positive). Settled is computed: open, with R ≥ X. If A + R turns positive (more came back
// than I paid), the excess is income. An allocation whose expense is gone, or is no longer an
// expense, counts as not matched: the refund stays a refund with nothing to pay back.

/// What the refunds and advances of a set of movements mean. Built once from every block, since
/// a refund in November may pay back a dinner of October.
public struct Advances: Sendable {
    private struct Target: Sendable {
        let split: Split
        let movement: Movement
    }

    /// Every live expense split, by id: what an allocation may point to.
    private let expenses: [UUID: Target]
    /// Per expense split: the refunds matched to it (refund split id, movement, amount).
    private let refundsByExpense: [UUID: [MatchedRefund]]

    public init(_ blocks: [MovementBlock]) {
        var expenses: [UUID: Target] = [:]
        for block in blocks where block.movement.mergedInto == nil {
            for split in block.splits where split.kind == .expense {
                expenses[split.id] = Target(split: split, movement: block.movement)
            }
        }
        var refunds: [UUID: [MatchedRefund]] = [:]
        for block in blocks where block.movement.mergedInto == nil {
            for split in block.splits where split.kind == .refund {
                for allocation in split.allocations where expenses[allocation.expenseSplitID] != nil
                {
                    refunds[allocation.expenseSplitID, default: []].append(
                        MatchedRefund(
                            refundSplitID: split.id, movement: block.movement,
                            amount: allocation.amount))
                }
            }
        }
        self.expenses = expenses
        self.refundsByExpense = refunds
    }

    // MARK: - An expense

    /// The refunds matched to an expense split, oldest first.
    public func refunds(of expenseSplitID: UUID) -> [MatchedRefund] {
        (refundsByExpense[expenseSplitID] ?? []).sorted {
            ($0.movement.date, $0.refundSplitID.uuidString)
                < ($1.movement.date, $1.refundSplitID.uuidString)
        }
    }

    /// R: what the refunds matched to an expense pay back, positive, in the base currency.
    /// `excluding` leaves out one refund (the one I am matching again).
    public func refunded(_ expenseSplitID: UUID, excluding refundSplitID: UUID? = nil) -> Decimal {
        (refundsByExpense[expenseSplitID] ?? [])
            .filter { $0.refundSplitID != refundSplitID }
            .reduce(0) { $0 + $1.amount.amount }
    }

    /// X: what I expect back, positive, in the base currency. Nil without an advance, or when I
    /// don't know yet. Still computed once closed, to show it.
    public static func expected(of split: Split, in movement: Movement) -> Decimal? {
        let paid = -baseAmount(of: split, in: movement)
        switch split.advance?.mode {
        case .equalSplit(let parts):
            guard parts > 0 else { return nil }
            return max(0, paid * Decimal(parts - 1) / Decimal(parts)).roundedToCents
        case .myPart(let part):
            return max(0, paid - part.amount)
        case .unknown, nil:
            return nil
        }
    }

    /// My share of an expense split (rule 5), signed like the expense, in the base currency:
    /// −25 for my quarter of a −100 dinner. Positive when more came back than I paid.
    public func myShare(of split: Split, in movement: Movement) -> Decimal {
        let amount = Self.baseAmount(of: split, in: movement)
        let refunded = refunded(split.id)
        guard let advance = split.advance, advance.closedOn == nil,
            let expected = Self.expected(of: split, in: movement)
        else { return amount + refunded }
        return amount + max(expected, refunded)
    }

    /// Where an expense I paid for others too stands, to show it. Nil for an expense with no
    /// advance and no refund matched to it.
    public func status(of split: Split, in movement: Movement, baseCurrency: String)
        -> AdvanceStatus?
    {
        guard split.kind == .expense, split.advance != nil || refundsByExpense[split.id] != nil
        else { return nil }
        let money = { (amount: Decimal) in try! Money(amount, currency: baseCurrency) }
        let expected = Self.expected(of: split, in: movement)
        let refunded = refunded(split.id)
        let state: AdvanceStatus.State =
            if split.advance == nil {
                .none
            } else if split.advance?.closedOn != nil {
                .closed
            } else if let expected, refunded >= expected {
                .settled
            } else {
                .open
            }
        return AdvanceStatus(
            paid: money(-Self.baseAmount(of: split, in: movement)),
            expected: expected.map(money), refunded: money(refunded),
            myShare: money(-myShare(of: split, in: movement)), state: state,
            isProvisional: Self.isProvisional(split))
    }

    /// Whether I can say I paid for others too: only on an expense of money that went out
    /// (money that came in, even classified as an expense, pays nobody's share).
    public static func canPayForOthers(_ split: Split) -> Bool {
        split.kind == .expense && split.amount.isNegative
    }

    /// Whether an expense counts only provisionally: an open "I don't know yet".
    public static func isProvisional(_ split: Split) -> Bool {
        split.kind == .expense && split.advance?.mode == .unknown && split.advance?.closedOn == nil
    }

    // MARK: - A refund

    /// The part of a refund split matched to expenses that are still there, in the base
    /// currency. The rest counts on its own, in the refund's category and month.
    public func matched(_ refund: Split) -> Decimal {
        refund.allocations.filter { expenses[$0.expenseSplitID] != nil }
            .reduce(0) { $0 + $1.amount.amount }
    }

    /// What to propose when I match a refund to several expenses: the refund divided in
    /// proportion to what is still missing on each (expected minus already paid back by other
    /// refunds; the whole expense when I don't know), to the cent, the rounding on the last one.
    /// Then I can change them.
    public func proposeAllocations(
        of refund: Money, refundSplitID: UUID, to expenseSplitIDs: [UUID]
    ) -> [RefundAllocation] {
        let targets = expenseSplitIDs.compactMap { id in expenses[id].map { (id, $0) } }
        guard !targets.isEmpty, refund.amount > 0 else { return [] }
        let missing = targets.map { id, target in
            let paid = -Self.baseAmount(of: target.split, in: target.movement)
            let expected = Self.expected(of: target.split, in: target.movement) ?? paid
            return max(0, expected - refunded(id, excluding: refundSplitID))
        }
        let total = missing.reduce(0, +)
        let weights =
            total > 0
            ? missing
            : targets.map { -Self.baseAmount(of: $0.1.split, in: $0.1.movement) }
        let weightTotal = weights.reduce(0, +)
        guard weightTotal > 0 else { return [] }
        var left = refund.amount
        var proposed: [RefundAllocation] = []
        for (index, (id, _)) in targets.enumerated() {
            let amount =
                index == targets.count - 1
                ? left : (refund.amount * weights[index] / weightTotal).roundedToCents
            left -= amount
            guard amount > 0 else { continue }
            proposed.append(
                RefundAllocation(
                    expenseSplitID: id, amount: try! Money(amount, currency: refund.currency)))
        }
        return proposed
    }

    // MARK: -

    /// A split in the base currency: its share of the movement's `baseAmount`. On an account
    /// in the base currency the two amounts are the same, so this is the split's own amount.
    public static func baseAmount(of split: Split, in movement: Movement) -> Decimal {
        let amount = movement.amount.amount
        guard amount != 0 else { return 0 }
        if movement.baseAmount.amount == amount { return split.amount.amount }
        return split.amount.amount * movement.baseAmount.amount / amount
    }
}

/// A refund matched to an expense, seen from the expense.
public struct MatchedRefund: Hashable, Sendable {
    public let refundSplitID: UUID
    /// The refund's movement (who paid me back, when).
    public let movement: Movement
    /// Positive, in the base currency.
    public let amount: Money
}

/// Where an expense I paid for others stands. Amounts are positive, in the base currency.
public struct AdvanceStatus: Hashable, Sendable {
    public enum State: Hashable, Sendable {
        /// Waiting for money back.
        case open
        /// Everything expected came back.
        case settled
        /// I closed it by hand: the rest is mine.
        case closed
        /// No advance: only refunds matched to it (a return).
        case none
    }

    /// What I paid.
    public let paid: Money
    /// What I expect back; nil when I don't know yet (or no advance).
    public let expected: Money?
    /// What came back so far.
    public let refunded: Money
    /// What is mine: what I paid minus what came back (or what I expect back while open).
    /// Negative when more came back than I paid (the excess is income).
    public let myShare: Money
    public let state: State
    /// An open "I don't know yet": its month is provisional.
    public let isProvisional: Bool

    /// What I still wait for: expected minus what came back, never below zero. Nil when I don't
    /// know how much to expect.
    public var missing: Money? {
        expected.map { try! Money(max(0, $0.amount - refunded.amount), currency: $0.currency) }
    }
}

extension Decimal {
    /// To the cent, half away from zero ("25.005" → "25.01").
    var roundedToCents: Decimal {
        var value = self
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 2, .plain)
        return rounded
    }
}
