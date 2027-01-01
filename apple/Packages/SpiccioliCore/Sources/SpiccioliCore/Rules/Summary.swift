import Foundation

// The summary (Riepilogo): where the money went in a month. Statistics read the meaning, not the
// facts (rule 4), so they sum splits, not movements, in the base currency:
// - expense: my share of it (`Advances`, rule 5) is spending in its category, in its month: a
//   100 € dinner divided by 4 counts 25 €. If more came back than I paid, the excess is income.
//   An open "I don't know yet" counts what is left after the refunds so far, and makes its
//   month provisional;
// - refund: the part matched to expenses lowers them, in their month and category (through my
//   share above), so it does not count here. The rest (a return of something bought before the
//   app) lowers the spending of the refund's category in its month;
// - income: income;
// - transfer: never, so the two halves of a transfer are not counted at all;
// - not classified yet: on its own, so the totals never hide what is still to say.
// Cash I don't follow (`Account.isUntrackedCash`) is the exception: what I withdraw into it is
// spent on the day I withdraw it, on a line of its own (`cash`, "Contanti"), and a deposit back
// to the bank lowers it. Expenses typed on that cash, and what is still to classify there, do not
// count: they would count the withdrawal twice. Its refunds and income count as always. Turning
// tracking on or off changes past months too, since nothing is rewritten.
// Meal vouchers are restricted money (a property of the account type): a lunch paid with them is
// spending and a top-up is income, like any other, but each total says how much of it was vouchers,
// and what is left of the month (`net`) counts real money only. What decides is the account of the
// expense, so my share of a lunch paid with vouchers stays vouchers even when a friend pays me
// back in real money; a refund matched to nothing counts on the account it came back to.
// A split counts in the month of its payment day, pending ones too: a payment is spent even
// before the bank books it. A split that counts on several months (`Accrual`, the yearly car tax)
// counts its part of my share in each of them instead, wherever the payment is (case 6). A run of
// days that is not a month (a week) counts every split whole on its payment day.

public enum Summary {
    /// What `blocks` mean for `month`. Subcategories add up into their top-level category.
    /// `untrackedCash`: the ids of the cash accounts I don't follow. `mealVouchers`: the ids of
    /// the meal voucher accounts. `window`: only the movements paid from its start count; a
    /// refund still pays back an expense before it.
    public static func spending(
        of blocks: [MovementBlock], in month: CalendarMonth, categories: CategoryTree,
        baseCurrency: String, untrackedCash: Set<UUID> = [], mealVouchers: Set<UUID> = [],
        window: TrackingWindow = .always
    ) -> SpendingSummary {
        spending(
            of: blocks, in: Period(month: month), categories: categories,
            baseCurrency: baseCurrency, untrackedCash: untrackedCash,
            mealVouchers: mealVouchers, window: window)
    }

    /// The same for any run of payment days, such as a week (`CalendarWeek.days`): every split
    /// counts whole on its payment day, one that counts on several months too.
    public static func spending(
        of blocks: [MovementBlock], during days: ClosedRange<CalendarDay>,
        categories: CategoryTree, baseCurrency: String, untrackedCash: Set<UUID> = [],
        mealVouchers: Set<UUID> = [], window: TrackingWindow = .always
    ) -> SpendingSummary {
        spending(
            of: blocks, in: Period(days: days), categories: categories,
            baseCurrency: baseCurrency, untrackedCash: untrackedCash,
            mealVouchers: mealVouchers, window: window)
    }

    private static func spending(
        of blocks: [MovementBlock], in period: Period, categories: CategoryTree,
        baseCurrency: String, untrackedCash: Set<UUID>, mealVouchers: Set<UUID>,
        window: TrackingWindow
    ) -> SpendingSummary {
        var cash: Decimal = 0
        var unclassified: Decimal = 0
        var unclassifiedMovements = 0
        // A refund of a counted expense may be in another month, or before the window.
        let advances = Advances(blocks)
        let blocks = window.shown(live(blocks))
        let tally = Tally(
            of: blocks, advances: advances, categories: categories, period: period,
            mealVouchers: mealVouchers
        ) { block, split in
            !(split.kind == .expense && untrackedCash.contains(block.movement.accountID))
        }
        var income = tally.income
        for block in blocks {
            let onUntrackedCash = untrackedCash.contains(block.movement.accountID)
            let onVouchers = mealVouchers.contains(block.movement.accountID)
            var toClassify = false
            for split in block.splits where period.counts(split, in: block) {
                let base = Advances.baseAmount(of: split, in: block.movement)
                switch split.kind {
                case .income:
                    income.add(period.part(of: base, split), onVouchers: onVouchers)
                case .transfer:
                    if isWithdrawal(split, into: untrackedCash) { cash -= base }
                case nil:
                    guard !onUntrackedCash else { continue }
                    toClassify = true
                    if base < 0 { unclassified -= base }
                case .expense, .refund:
                    continue  // in the tally
                }
            }
            if toClassify { unclassifiedMovements += 1 }
        }
        let money = { (amount: Decimal) in try! Money(amount, currency: baseCurrency) }
        let spent = tally.spentTotal
        let totalExpenses = spent.total + cash
        return SpendingSummary(
            days: period.days, expenses: tally.expenses(baseCurrency: baseCurrency),
            cash: money(cash),
            totalExpenses: money(totalExpenses), voucherExpenses: money(spent.vouchers),
            totalIncome: money(income.total), voucherIncome: money(income.vouchers),
            net: money((income.total - income.vouchers) - (totalExpenses - spent.vouchers)),
            unclassified: money(unclassified),
            unclassifiedMovements: unclassifiedMovements, isProvisional: tally.isProvisional)
    }

    /// The movements behind one line of the summary: those with spending or refunds in
    /// `categoryID` (nil: "no category") or in its subcategories, each with how much it counts
    /// there (my share, or its part this month when it counts on several) and how much it was.
    /// A refund all matched to expenses counts in their month, not here. Expenses on cash I
    /// don't follow are not in any line. Newest first.
    public static func lines(
        of blocks: [MovementBlock], in month: CalendarMonth, categoryID: UUID?,
        categories: CategoryTree, baseCurrency: String, untrackedCash: Set<UUID> = [],
        window: TrackingWindow = .always
    ) -> [SummaryLine] {
        let tally = Tally(
            of: window.shown(live(blocks)), advances: Advances(blocks), categories: categories,
            period: Period(month: month)
        ) { block, split in
            (split.categoryID == categoryID
                || (categoryID != nil && root(of: split.categoryID, in: categories) == categoryID))
                && !(split.kind == .expense && untrackedCash.contains(block.movement.accountID))
        }
        return tally.lines(baseCurrency: baseCurrency)
    }

    /// The movements behind the "Contanti" line: withdrawals into cash I don't follow (and
    /// deposits back, negative), newest first.
    public static func cashLines(
        of blocks: [MovementBlock], in month: CalendarMonth, untrackedCash: Set<UUID>,
        baseCurrency: String, window: TrackingWindow = .always
    ) -> [SummaryLine] {
        let paid = counted(window.shown(blocks), during: month.days)
        let lines = paid.compactMap { block -> SummaryLine? in
            let withdrawals = block.splits.filter { isWithdrawal($0, into: untrackedCash) }
            guard !withdrawals.isEmpty else { return nil }
            let withdrawn = -withdrawals.map {
                Advances.baseAmount(of: $0, in: block.movement)
            }.reduce(0, +)
            let amount = try! Money(withdrawn, currency: baseCurrency)
            return SummaryLine(block: block, amount: amount, paid: amount, isProvisional: false)
        }
        return newestFirst(lines)
    }

    /// A transfer into (or, when positive, back from) cash I don't follow. Only the half that
    /// points at the cash counts, so a transfer is never counted twice.
    private static func isWithdrawal(_ split: Split, into untrackedCash: Set<UUID>) -> Bool {
        guard split.kind == .transfer, let to = split.transferAccountID else { return false }
        return untrackedCash.contains(to)
    }

    static func newestFirst(_ lines: [SummaryLine]) -> [SummaryLine] {
        lines.sorted {
            ($0.block.movement.date, $0.block.id.uuidString) > (
                $1.block.movement.date, $1.block.id.uuidString
            )
        }
    }

    /// The movements paid on `days` (a transfer never counts on several months).
    static func counted(_ blocks: [MovementBlock], during days: ClosedRange<CalendarDay>)
        -> [MovementBlock]
    {
        live(blocks).filter { days.contains($0.movement.date) }
    }

    /// Without the movements merged into another: their facts live on the survivor.
    static func live(_ blocks: [MovementBlock]) -> [MovementBlock] {
        blocks.filter { $0.movement.mergedInto == nil }
    }

    /// The top-level category a category adds up into. A category the tree does not know yet
    /// (not synced) stands on its own.
    static func root(of categoryID: UUID?, in categories: CategoryTree) -> UUID? {
        guard let categoryID, let parentID = categories[categoryID]?.parentID else {
            return categoryID
        }
        return parentID
    }

    /// Largest spending first; ties in the order of the category tree, "no category" last.
    static func sorted(_ totals: [CategoryTotal], in categories: CategoryTree)
        -> [CategoryTotal]
    {
        let order = Dictionary(
            uniqueKeysWithValues: categories.all.enumerated().map { ($1.id, $0) })
        let rank = { (total: CategoryTotal) in total.categoryID.flatMap { order[$0] } ?? Int.max }
        return totals.sorted {
            $0.amount.amount != $1.amount.amount
                ? $0.amount.amount > $1.amount.amount : rank($0) < rank($1)
        }
    }
}

/// My share of expenses and refunds (rule 5), the accounting `Summary` and `Events` share:
/// - an expense counts my share: a 100 € dinner divided by 4 counts 25 €; if more came back than
///   I paid, the excess is `income`. An open "I don't know yet" makes it provisional;
/// - a refund counts only the part not matched to expenses: the matched part already lowered
///   their share. That is why `advances` must see every block, not only the counted ones: a
///   refund matched to a counted expense may be anywhere.
/// Other kinds are left to the caller. `includes` says which splits count (a category, an
/// event); `period`, when there is one, the days they count in and the part of a split that
/// counts on several months; `mealVouchers` the accounts whose part is also counted apart.
struct Tally {
    /// An amount, and how much of it is on a meal voucher account.
    struct Amount {
        private(set) var total: Decimal = 0
        private(set) var vouchers: Decimal = 0

        mutating func add(_ amount: Decimal, onVouchers: Bool) {
            total += amount
            if onVouchers { vouchers += amount }
        }

        static func + (a: Amount, b: Amount) -> Amount {
            Amount(total: a.total + b.total, vouchers: a.vouchers + b.vouchers)
        }
    }

    /// Top-level category → category → spent (positive when money went out).
    private(set) var spent: [UUID?: [UUID?: Amount]] = [:]
    /// Expenses where more came back than I paid.
    private(set) var income = Amount()
    private(set) var isProvisional = false
    private var counted:
        [(
            block: MovementBlock, spent: Decimal, paid: Decimal, provisional: Bool,
            accrual: AccrualMonth?
        )] = []
    private let categories: CategoryTree

    init(
        of blocks: [MovementBlock], advances: Advances, categories: CategoryTree,
        period: Period? = nil, mealVouchers: Set<UUID> = [],
        includes: (MovementBlock, Split) -> Bool
    ) {
        self.categories = categories
        for block in blocks {
            let onVouchers = mealVouchers.contains(block.movement.accountID)
            var spentHere: Decimal = 0
            var paid: Decimal = 0
            var provisional = false
            var counts = false
            var accrual: AccrualMonth?
            for split in block.splits
            where includes(block, split) && period?.counts(split, in: block) ?? true {
                let base = Advances.baseAmount(of: split, in: block.movement)
                let part = { (amount: Decimal) in period?.part(of: amount, split) ?? amount }
                let leaf = split.categoryID
                let root = Summary.root(of: leaf, in: categories)
                switch split.kind {
                case .expense:
                    let share = part(advances.myShare(of: split, in: block.movement))
                    if share > 0 {
                        income.add(share, onVouchers: onVouchers)
                    } else {
                        spent[root, default: [:]][leaf, default: Amount()]
                            .add(-share, onVouchers: onVouchers)
                    }
                    spentHere -= min(0, share)
                    provisional = provisional || Advances.isProvisional(split)
                case .refund:
                    let unmatched = part(base - advances.matched(split))
                    guard unmatched != 0 else { continue }
                    spent[root, default: [:]][leaf, default: Amount()]
                        .add(-unmatched, onVouchers: onVouchers)
                    spentHere -= unmatched
                case .income, .transfer, nil:
                    continue
                }
                paid -= base
                counts = true
                accrual = accrual ?? period?.month(of: split)
            }
            isProvisional = isProvisional || provisional
            if counts { counted.append((block, spentHere, paid, provisional, accrual)) }
        }
    }

    var spentTotal: Amount { spent.values.flatMap(\.values).reduce(Amount(), +) }

    /// One per top-level category, largest first, each with its subcategories.
    func expenses(baseCurrency: String) -> [CategoryTotal] {
        let money = { (amount: Decimal) in try! Money(amount, currency: baseCurrency) }
        let totals = spent.map { root, leaves in
            let children = leaves.filter { $0.key != root }.map {
                CategoryTotal(
                    categoryID: $0.key, amount: money($0.value.total),
                    vouchers: money($0.value.vouchers), children: [])
            }
            let all = leaves.values.reduce(Amount(), +)
            return CategoryTotal(
                categoryID: root, amount: money(all.total), vouchers: money(all.vouchers),
                children: Summary.sorted(children, in: categories))
        }
        return Summary.sorted(totals, in: categories)
    }

    /// The movements that count, each with how much (my share) and how much it was. Newest first.
    func lines(baseCurrency: String) -> [SummaryLine] {
        let money = { (amount: Decimal) in try! Money(amount, currency: baseCurrency) }
        return Summary.newestFirst(
            counted.map {
                SummaryLine(
                    block: $0.block, amount: money($0.spent), paid: money($0.paid),
                    isProvisional: $0.provisional, accrual: $0.accrual)
            })
    }
}

/// The days a summary counts: a month, where a split that counts on several months counts its
/// part, or any other run of days (a week), where every split counts whole on its payment day.
struct Period {
    let days: ClosedRange<CalendarDay>
    /// Nil for a run of days that is not a month.
    private let month: CalendarMonth?

    init(month: CalendarMonth) {
        self.days = month.days
        self.month = month
    }

    init(days: ClosedRange<CalendarDay>) {
        self.days = days
        self.month = nil
    }

    /// Whether some of `split` counts here: its payment day is in the days, or this is one of
    /// its months.
    func counts(_ split: Split, in block: MovementBlock) -> Bool {
        guard let month, let accrual = split.accrual else {
            return days.contains(block.movement.date)
        }
        return accrual.index(of: month) != nil
    }

    /// The part of `amount` (of `split`, in the base currency) that counts here: all of it, or
    /// this month's part when it counts on several. Only for a split that `counts`.
    func part(of amount: Decimal, _ split: Split) -> Decimal {
        guard let month, let part = split.accrual?.part(of: amount, in: month) else {
            return amount
        }
        return part
    }

    /// Which of the months of `split` this is, when it counts on several.
    func month(of split: Split) -> AccrualMonth? {
        guard let month, let accrual = split.accrual, let index = accrual.index(of: month) else {
            return nil
        }
        return AccrualMonth(number: index + 1, of: accrual.months)
    }
}

/// Where the money went in a month (or a week), in the base currency. Spending is positive
/// ("I spent 320 €").
public struct SpendingSummary: Hashable, Sendable {
    /// The payment days counted.
    public let days: ClosedRange<CalendarDay>
    /// One per top-level category, largest first, each with its subcategories.
    public let expenses: [CategoryTotal]
    /// Withdrawn into cash I don't follow, counted as spent ("Contanti"): already in
    /// `totalExpenses`. Zero when I follow my cash.
    public let cash: Money
    public let totalExpenses: Money
    /// How much of `totalExpenses` I paid with meal vouchers.
    public let voucherExpenses: Money
    public let totalIncome: Money
    /// How much of `totalIncome` is meal vouchers: their top-ups.
    public let voucherIncome: Money
    /// What is left of the month in real money: income minus spending, both without vouchers.
    public let net: Money
    /// The money that went out and is not classified yet.
    public let unclassified: Money
    /// How many movements still have a part to classify.
    public let unclassifiedMovements: Int
    /// Some spending is an open "I don't know yet": the month may still change.
    public let isProvisional: Bool

    /// Vouchers came in or went out: `net` leaves them out, so it is not the difference of the
    /// two totals.
    public var hasVouchers: Bool { voucherExpenses.amount != 0 || voucherIncome.amount != 0 }
}

/// Spending in a category: expenses minus refunds, positive when money went out.
public struct CategoryTotal: Hashable, Sendable, Identifiable {
    /// Nil: spending with no category.
    public let categoryID: UUID?
    public let amount: Money
    /// How much of `amount` I paid with meal vouchers.
    public let vouchers: Money
    /// Only on a top-level category: its subcategories that have spending, largest first.
    public let children: [CategoryTotal]

    public var id: UUID? { categoryID }
}

/// A movement behind a line of the summary, and how much of it counts there.
public struct SummaryLine: Hashable, Sendable, Identifiable {
    public let block: MovementBlock
    /// What counts: my share ("25 €").
    public let amount: Money
    /// What it was before refunds and advances ("of 100 €"): the same as `amount` for an
    /// expense I paid only for me.
    public let paid: Money
    /// An open "I don't know yet": what counts may still change.
    public let isProvisional: Bool
    /// When it counts on several months: which one this is ("3 of 12"), and `amount` is its part.
    public let accrual: AccrualMonth?

    public init(
        block: MovementBlock, amount: Money, paid: Money, isProvisional: Bool,
        accrual: AccrualMonth? = nil
    ) {
        self.block = block
        self.amount = amount
        self.paid = paid
        self.isProvisional = isProvisional
        self.accrual = accrual
    }

    public var id: UUID { block.id }
}

/// One of the months a split counts in: the 3rd of 12.
public struct AccrualMonth: Hashable, Sendable {
    /// From 1.
    public let number: Int
    public let of: Int
}
