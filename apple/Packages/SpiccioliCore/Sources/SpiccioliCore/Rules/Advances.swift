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
//
// Who owes me (debtors): each person listed on the advance expects the share I wrote, or else an
// equal one that follows the amount. Divided by N: a share each (|A|/N), the people I did not
// list cover the rest. My part is P: what I did not write, divided among the others I listed.
// Don't know yet: names only. What a person gave back is what the refunds they sent (the refund
// split's person) pay back to this expense.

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
                            amount: allocation.amount, personID: split.personID))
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

    /// What "my part is…" starts from on an expense of `paid` (positive): half of it, to the
    /// cent, half a cent away from zero.
    public static func proposedMyPart(paid: Money) -> Money {
        try! Money((paid.amount / 2).roundedToCents, currency: paid.currency)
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

    // MARK: - Who owes me

    /// What each debtor of an expense expects to give back, in the order I listed them: the share
    /// I wrote, or else an equal one (nil when I don't know yet). Positive, in the base currency.
    public static func debtorShares(of split: Split, in movement: Movement) -> [(UUID, Decimal?)] {
        guard let advance = split.advance else { return [] }
        let debtors = advance.debtors
        let paid = -baseAmount(of: split, in: movement)
        switch advance.mode {
        case .unknown:
            return debtors.map { ($0.personID, $0.share?.amount) }
        case .equalSplit(let parts):
            let equal = parts > 0 ? max(0, paid / Decimal(parts)).roundedToCents : 0
            return debtors.map { ($0.personID, $0.share?.amount ?? equal) }
        case .myPart:
            let expected = expected(of: split, in: movement) ?? 0
            let written = debtors.compactMap(\.share?.amount).reduce(0, +)
            let open = debtors.filter { $0.share == nil }
            var left = max(0, expected - written)
            let each = open.isEmpty ? 0 : (left / Decimal(open.count)).roundedToCents
            return debtors.map { debtor in
                if let share = debtor.share { return (debtor.personID, share.amount) }
                let share = debtor.personID == open.last?.personID ? left : min(each, left)
                left -= share
                return (debtor.personID, share)
            }
        }
    }

    /// What `personID` gave back for an expense: the refunds they sent, matched to it.
    public func refunded(_ expenseSplitID: UUID, by personID: UUID) -> Decimal {
        (refundsByExpense[expenseSplitID] ?? []).filter { $0.personID == personID }
            .reduce(0) { $0 + $1.amount.amount }
    }

    /// Where each person who owes me on an expense stands, in the order I listed them.
    public func debtorStatus(of split: Split, in movement: Movement, baseCurrency: String)
        -> [DebtorStatus]
    {
        let money = { (amount: Decimal) in try! Money(amount, currency: baseCurrency) }
        let written = Set(split.advance?.debtors.filter { $0.share != nil }.map(\.personID) ?? [])
        return Self.debtorShares(of: split, in: movement).map { personID, share in
            DebtorStatus(
                personID: personID, expected: share.map(money),
                refunded: money(refunded(split.id, by: personID)),
                isShareWritten: written.contains(personID))
        }
    }

    /// Everyone who still owes me something, over every open advance: how much, since when, on
    /// which expenses. What the people I did not list owe (divided by 4 with 2 names) goes to a
    /// debt with no person. Oldest first. Closed and settled advances owe nothing.
    public func openDebts(baseCurrency: String) -> [OpenDebt] {
        var debts: [UUID?: OpenDebt.Builder] = [:]
        let open = expenses.values.filter {
            status(of: $0.split, in: $0.movement, baseCurrency: baseCurrency)?.state == .open
        }
        for target in open {
            let (split, movement) = (target.split, target.movement)
            let debtors = debtorStatus(of: split, in: movement, baseCurrency: baseCurrency)
            var named: Decimal = 0
            for debtor in debtors {
                let missing = debtor.missing?.amount
                if let missing, missing <= 0 { continue }  // they gave it all back
                named += missing ?? 0
                debts[debtor.personID, default: .init()].add(missing, owedOn: movement)
            }
            guard !Self.namesEveryone(split.advance, debtors: debtors.count) else { continue }
            let missing = status(of: split, in: movement, baseCurrency: baseCurrency)?.missing
            if let missing {
                let unnamed = missing.amount - named
                if unnamed > 0 { debts[nil, default: .init()].add(unnamed, owedOn: movement) }
            } else {
                debts[nil, default: .init()].add(nil, owedOn: movement)
            }
        }
        return debts.map { $1.debt(of: $0, baseCurrency: baseCurrency) }.sorted {
            ($0.since, $0.personID == nil ? 1 : 0, $1.missing.amount)
                < ($1.since, $1.personID == nil ? 1 : 0, $0.missing.amount)
        }
    }

    /// Whether the debtors listed cover all I expect back: then nobody unnamed owes me (and the
    /// cent lost dividing 100 by 3 is nobody's debt).
    private static func namesEveryone(_ advance: Advance?, debtors: Int) -> Bool {
        guard debtors > 0, let advance else { return false }
        if case .equalSplit(let parts) = advance.mode { return debtors >= parts - 1 }
        return true
    }

    /// Who probably sent a refund matched to `expenseSplitIDs`: the only person owing me on them
    /// whose name is in the refund's counterparty or description (case and accents aside).
    /// Nil when nobody, or more than one, fits.
    public func proposeSender(
        of refund: Movement, for expenseSplitIDs: [UUID], people: [Person]
    ) -> UUID? {
        let owing = Set(
            expenseSplitIDs.flatMap { expenses[$0]?.split.advance?.debtors.map(\.personID) ?? [] })
        let texts = [refund.counterparty, refund.description].compactMap { $0 }.map(Rule.folded)
        let fitting = people.filter { person in
            let name = Rule.folded(person.name)
            return owing.contains(person.id) && !name.isEmpty
                && texts.contains { $0.contains(name) }
        }
        return fitting.count == 1 ? fitting[0].id : nil
    }

    // MARK: - A refund

    /// The part of a refund split matched to expenses that are still there, in the base
    /// currency. The rest counts on its own, in the refund's category and month.
    public func matched(_ refund: Split) -> Decimal {
        refund.allocations.filter { expenses[$0.expenseSplitID] != nil }
            .reduce(0) { $0 + $1.amount.amount }
    }

    /// What a refund leaves unmatched once these allocations pay back expenses: negative when
    /// they add up to more than the refund. Throws when an allocation is in another currency.
    public static func unmatched(of refund: Money, after allocations: [RefundAllocation])
        throws(MoneyError) -> Money
    {
        var rest = refund
        for allocation in allocations {
            rest = try rest.subtracting(allocation.amount)
        }
        return rest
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
    /// Who sent it, if I said so.
    public let personID: UUID?
}

/// Where someone who owes me on an expense stands. Amounts are positive, in the base currency.
public struct DebtorStatus: Hashable, Sendable {
    public let personID: UUID
    /// What they owe me; nil when I don't know yet.
    public let expected: Money?
    /// What the refunds they sent pay back to this expense.
    public let refunded: Money
    /// I wrote their share; otherwise it is an equal one.
    public let isShareWritten: Bool

    /// What they still owe me, never below zero. Nil when I don't know how much to expect.
    public var missing: Money? {
        expected.map { try! Money(max(0, $0.amount - refunded.amount), currency: $0.currency) }
    }
}

/// What one person still owes me, over all my open advances. Amounts are positive, in the base
/// currency.
public struct OpenDebt: Hashable, Sendable, Identifiable {
    /// Nil: the people I did not name on the advance.
    public let personID: UUID?
    /// What they still owe me where I know how much.
    public let missing: Money
    /// On some expense I don't know yet how much they owe.
    public let hasUnknownShare: Bool
    /// The payment day of the oldest expense they still owe me on.
    public let since: CalendarDay
    /// The movements of those expenses, oldest first.
    public let movementIDs: [UUID]

    public var id: UUID? { personID }

    fileprivate struct Builder {
        var missing: Decimal = 0
        var hasUnknownShare = false
        var movements: [Movement] = []

        mutating func add(_ amount: Decimal?, owedOn movement: Movement) {
            missing += amount ?? 0
            hasUnknownShare = hasUnknownShare || amount == nil
            if !movements.contains(where: { $0.id == movement.id }) { movements.append(movement) }
        }

        func debt(of personID: UUID?, baseCurrency: String) -> OpenDebt {
            let oldest = movements.sorted {
                ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString)
            }
            return OpenDebt(
                personID: personID, missing: try! Money(missing, currency: baseCurrency),
                hasUnknownShare: hasUnknownShare, since: oldest[0].date,
                movementIDs: oldest.map(\.id))
        }
    }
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
