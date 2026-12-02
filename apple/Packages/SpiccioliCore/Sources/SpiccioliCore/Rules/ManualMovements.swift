import Foundation

// Movements I type (cash, a coffee paid by card before the bank says so), balances, and
// counting the cash. Facts I type are mine until a source row replaces them (reconciliation).

/// Why a typed movement cannot be saved as it is.
public enum ManualMovementError: Error, Equatable, Sendable {
    case zeroAmount
    /// The amount is not in the account's currency (or the base currency is not a currency).
    case wrongCurrency
    /// The bank's facts are not mine to change (rule 2): only typed, unreconciled movements.
    case notEditable
    case categoryDoesNotFitKind
}

extension MovementBlock {
    /// A movement I just typed: booked the day I paid, seen, with one split of mine. In a
    /// foreign currency it waits for its value in `baseCurrency` from the server.
    public static func typed(
        id: UUID = UUID.v7(), account: Account, date: CalendarDay, amount: Money,
        baseCurrency: String, counterparty: String?, description: String = "",
        title: String? = nil, kind: SplitKind?, category: Category?, now: Date = Date()
    ) throws(ManualMovementError) -> MovementBlock {
        guard amount.amount != 0 else { throw .zeroAmount }
        guard amount.currency == account.currency else { throw .wrongCurrency }
        let baseAmount = try Movement.provisionalBase(of: amount, in: baseCurrency)
        let split = Split(
            id: UUID.v7(now: now), amount: amount, kind: kind, classifiedBy: .user,
            categoryID: category?.id)
        do throws(ClassificationError) {
            try split.checkCategory(category)
        } catch {
            throw .categoryDoesNotFitKind
        }
        return MovementBlock(
            movement: Movement(
                id: id, accountID: account.id, sourceRecordID: nil, date: date, bookingDate: date,
                amount: amount, originalAmount: nil, baseAmount: baseAmount,
                counterparty: Self.clean(counterparty), description: description, title: title,
                status: .booked, origin: .manual, review: .seen, mergedInto: nil,
                transferWith: nil, createdAt: now),
            splits: [split], splitsVersion: 0)
    }

    /// Whether I may still change its facts: typed by me and no source row has replaced them.
    public var isEditableByHand: Bool {
        movement.origin == .manual && movement.sourceRecordID == nil
            && movement.mergedInto == nil
    }

    /// The same typed movement with new facts. The splits follow the new amount (rule 1). The
    /// value in the base currency stays while amount, date and account do, as on the server;
    /// otherwise it waits for the server again.
    public func editedByHand(
        account: Account, date: CalendarDay, amount: Money, counterparty: String?,
        description: String
    ) throws(ManualMovementError) -> MovementBlock {
        guard isEditableByHand else { throw .notEditable }
        guard amount.amount != 0 else { throw .zeroAmount }
        guard amount.currency == account.currency else { throw .wrongCurrency }
        let old = movement
        let baseAmount =
            (old.accountID, old.date, old.amount) == (account.id, date, amount)
            ? old.baseAmount
            : try Movement.provisionalBase(of: amount, in: old.baseAmount.currency)
        var block = self
        block.movement = Movement(
            id: old.id, accountID: account.id, sourceRecordID: nil, date: date, bookingDate: date,
            amount: amount, originalAmount: nil, baseAmount: baseAmount,
            counterparty: Self.clean(counterparty), description: description, title: old.title,
            status: .booked, origin: .manual, review: old.review, mergedInto: nil,
            transferWith: old.transferWith, createdAt: old.createdAt)
        let realigned = realigned(to: amount)
        block.splits = realigned.splits
        if realigned.needsReview { block.movement.review = .needsReview }
        return block
    }

    /// Rule 1 after the amount changed (a tip, a pre-authorization settling, a typo fixed):
    /// a single split follows the amount silently; otherwise the difference goes on the
    /// largest split and the movement needs a look.
    public func realigned(to amount: Money) -> (splits: [Split], needsReview: Bool) {
        let total = splits.reduce(Decimal.zero) { $0 + $1.amount.amount }
        let difference = amount.amount - total
        guard difference != 0, !splits.isEmpty else { return (splits, false) }
        var realigned = splits
        guard splits.count > 1 else {
            realigned[0].amount = amount
            return (realigned, false)
        }
        let largest = largestSplitIndex!
        let current = realigned[largest].amount
        realigned[largest].amount =
            (try? Money(current.amount + difference, currency: current.currency))
            ?? current
        return (realigned, true)
    }

    /// The split that takes the difference when the amount changes: the largest in absolute
    /// value (ties: the smallest id, so every device picks the same one). Nil without splits.
    var largestSplitIndex: Int? {
        splits.indices.max {
            (abs(splits[$0].amount.amount), splits[$1].id.uuidString)
                < (abs(splits[$1].amount.amount), splits[$0].id.uuidString)
        }
    }

    private static func clean(_ text: String?) -> String? {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}

extension Movement {
    /// What a typed amount is worth in `baseCurrency` until the server says otherwise: the
    /// amount itself in the base currency; in another one zero, "awaiting its rate", because
    /// only the server has the exchange rates (facts). Counting zero leaves it out of the
    /// summary for a while, instead of counting 1000 yen as 1000 euros.
    static func provisionalBase(of amount: Money, in baseCurrency: String)
        throws(ManualMovementError) -> Money
    {
        if amount.currency == baseCurrency { return amount }
        guard let zero = try? Money(0, currency: baseCurrency) else { throw .wrongCurrency }
        return zero
    }

    /// A foreign amount whose value in the base currency the server has not sent yet.
    public var isAwaitingRate: Bool {
        amount.currency != baseAmount.currency && baseAmount.amount == 0 && amount.amount != 0
    }
}

/// Balances (rule 4): the last known balance plus the booked movements after it.
public enum Balances {
    /// The balance of `account` now. Movements count by booking day: a movement booked the
    /// same day as the snapshot is taken as already in it. Pending movements never count.
    /// Without a snapshot a manual account starts from zero; a bank account has no balance.
    /// A bank that only tells the available balance (Revolut): that figure as it is, because
    /// what was pending is already out of it and booking it later would take it away twice.
    public static func balance(
        of account: Account, snapshots: [BalanceSnapshot], movements: [Movement],
        calendar: Calendar = .current
    ) -> Money? {
        let last = lastSnapshot(of: account, snapshots: snapshots)
        guard last != nil || account.isManual else { return nil }
        if let last, last.type == .available { return last.amount }
        let start = last.map { CalendarDay($0.observedAt, calendar: calendar) }
        var total = last?.amount.amount ?? 0
        for movement in movements
        where movement.accountID == account.id && movement.mergedInto == nil {
            guard let booked = movement.bookingDate else { continue }
            if let start, booked <= start { continue }
            total += movement.amount.amount
        }
        return try? Money(total, currency: account.currency)
    }

    /// When the balance of `account` was last seen (by the bank, or counted by me): the snapshot
    /// its balance starts from. Nil when it never was.
    public static func lastObserved(of account: Account, snapshots: [BalanceSnapshot]) -> Date? {
        lastSnapshot(of: account, snapshots: snapshots)?.observedAt
    }

    /// All the balances in one figure without exchange rates (those are the server's facts):
    /// the sum of those in `base`, and a sum for each other currency, sorted by code.
    public static func total(_ balances: [Money], in base: String) throws(MoneyError) -> (
        base: Money, others: [Money]
    ) {
        var sums: [String: Decimal] = [:]
        for balance in balances { sums[balance.currency, default: 0] += balance.amount }
        let baseTotal = try Money(sums.removeValue(forKey: base) ?? 0, currency: base)
        let others = try sums.keys.sorted().map { code throws(MoneyError) in
            try Money(sums[code]!, currency: code)
        }
        return (baseTotal, others)
    }

    /// The latest booked snapshot of an account; the latest available one if there never was a
    /// booked one, and only in the account's currency (PayPal's account has none, its balance is
    /// in dollars).
    private static func lastSnapshot(of account: Account, snapshots: [BalanceSnapshot])
        -> BalanceSnapshot?
    {
        let own = snapshots.filter { $0.accountID == account.id }
        return latest(own.filter { $0.type == .booked })
            ?? latest(
                own.filter { $0.type == .available && $0.amount.currency == account.currency })
    }

    /// Ties: the largest id, as on every device.
    private static func latest(_ snapshots: [BalanceSnapshot]) -> BalanceSnapshot? {
        snapshots.max { ($0.observedAt, $0.id.uuidString) < ($1.observedAt, $1.id.uuidString) }
    }
}

/// "Conta i contanti": I say how much cash I have; what I counted becomes the new balance, and
/// the difference from what the app expected becomes a movement unless I say to correct the
/// balance only (decision log, 2026-11-27).
public struct CashCount: Sendable {
    /// How what I counted compares with what the app expected.
    public enum Gap: Equatable, Sendable {
        case matches
        /// I have this much less than expected.
        case missing(Money)
        /// I have this much more than expected.
        case extra(Money)

        /// Without an expected balance (nothing counted yet) the count simply matches.
        public init(counted: Money, expected: Money?) {
            let gap = counted.amount - (expected?.amount ?? counted.amount)
            guard gap != 0, let money = try? Money(abs(gap), currency: counted.currency) else {
                self = .matches
                return
            }
            self = gap < 0 ? .missing(money) : .extra(money)
        }
    }

    public let snapshot: BalanceSnapshot
    /// Nil when the count matches or I only correct the balance. An expense when I have less than
    /// expected; when I have more, "not classified yet": I say what it was.
    public let difference: MovementBlock?

    public init(
        account: Account, counted: Money, expected: Money?, baseCurrency: String,
        recordDifference: Bool = true, now: Date = Date(), today: CalendarDay
    ) throws(ManualMovementError) {
        guard account.isManual else { throw .notEditable }
        guard counted.currency == account.currency else { throw .wrongCurrency }
        snapshot = BalanceSnapshot(
            id: UUID.v7(now: now), accountID: account.id, amount: counted, type: .booked,
            observedAt: now)
        let gap = counted.amount - (expected?.amount ?? counted.amount)
        guard recordDifference, gap != 0, let amount = try? Money(gap, currency: account.currency)
        else {
            difference = nil
            return
        }
        difference = try MovementBlock.typed(
            account: account, date: today, amount: amount, baseCurrency: baseCurrency,
            counterparty: nil, description: "Conta dei contanti", kind: gap < 0 ? .expense : nil,
            category: nil,
            now: now)
    }
}
