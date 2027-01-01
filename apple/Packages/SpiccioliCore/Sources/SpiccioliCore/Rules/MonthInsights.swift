import Foundation

// What the Home's cards say beyond the totals: the month day by day, the months side by side, the
// largest expenses, where I spend the most. All counted as the month's summary counts (`Summary`:
// my share, unmatched refunds, untracked cash, the window), so they add up to its total.

extension Summary {
    /// The spending of each day of `month`. The days add up to the month's `totalExpenses`: a
    /// split that counts on several months and was paid outside this one counts on the 1st, and
    /// a withdrawal with its fee is one line.
    public static func days(
        of blocks: [MovementBlock], in month: CalendarMonth, categories: CategoryTree,
        baseCurrency: String, untrackedCash: Set<UUID> = [], window: TrackingWindow = .always
    ) -> MonthDays {
        let lines =
            expenseLines(
                of: blocks, in: month, categories: categories, baseCurrency: baseCurrency,
                untrackedCash: untrackedCash, window: window)
            + cashLines(
                of: blocks, in: month, untrackedCash: untrackedCash, baseCurrency: baseCurrency,
                window: window)
        let byDay = Dictionary(grouping: joined(lines)) { line in
            let paid = line.block.movement.date
            return month.contains(paid) ? paid : month.firstDay
        }
        return MonthDays(
            month: month,
            days: month.allDays.map { day in
                let lines = newestFirst(byDay[day] ?? [])
                return MonthDays.Day(
                    day: day, amount: sum(lines.map(\.amount), currency: baseCurrency),
                    lines: lines)
            })
    }

    /// Spending, income and what is left in each of the last `months` months up to `month`, from
    /// the month of the first movement shown on.
    public static func months(
        of blocks: [MovementBlock], endingIn month: CalendarMonth, months: Int = 6,
        categories: CategoryTree, baseCurrency: String, untrackedCash: Set<UUID> = [],
        mealVouchers: Set<UUID> = [], window: TrackingWindow = .always
    ) -> [MonthTotals] {
        shownMonths(of: blocks, endingIn: month, months: months, window: window).map { month in
            let summary = spending(
                of: blocks, in: month, categories: categories, baseCurrency: baseCurrency,
                untrackedCash: untrackedCash, mealVouchers: mealVouchers, window: window)
            return MonthTotals(
                month: month, expenses: summary.totalExpenses,
                voucherExpenses: summary.voucherExpenses, income: summary.totalIncome,
                voucherIncome: summary.voucherIncome, net: summary.net)
        }
    }

    /// The expenses of `month` that cost me the most, my share of each, largest first. Cash I
    /// withdraw is not one: it is not spent on anything yet.
    public static func largest(
        _ count: Int, of blocks: [MovementBlock], in month: CalendarMonth,
        categories: CategoryTree, baseCurrency: String, untrackedCash: Set<UUID> = [],
        window: TrackingWindow = .always
    ) -> [SummaryLine] {
        // The lines come newest first, and the sort is stable: equal amounts keep that order.
        let lines = expenseLines(
            of: blocks, in: month, categories: categories, baseCurrency: baseCurrency,
            untrackedCash: untrackedCash, window: window
        ).filter { $0.amount.amount > 0 }
        return Array(lines.sorted { $0.amount.amount > $1.amount.amount }.prefix(count))
    }

    /// Where the money of `month` went, by the movement's name (case and accents aside), largest
    /// first. A movement with no name is in none.
    public static func merchants(
        of blocks: [MovementBlock], in month: CalendarMonth, categories: CategoryTree,
        baseCurrency: String, untrackedCash: Set<UUID> = [], window: TrackingWindow = .always
    ) -> [MerchantTotal] {
        let lines = expenseLines(
            of: blocks, in: month, categories: categories, baseCurrency: baseCurrency,
            untrackedCash: untrackedCash, window: window)
        var byKey: [String: [SummaryLine]] = [:]
        for line in lines {
            guard let name = line.block.movement.name else { continue }
            let key = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            byKey[key, default: []].append(line)
        }
        return byKey.compactMap { key, lines -> MerchantTotal? in
            let amount = sum(lines.map(\.amount), currency: baseCurrency)
            guard amount.amount > 0, let name = lines.first?.block.movement.name else { return nil }
            return MerchantTotal(key: key, name: name, amount: amount, lines: lines)
        }
        .sorted { ($1.amount.amount, $0.key) < ($0.amount.amount, $1.key) }
    }

    /// Every line of the month's spending, in any category, without the cash. Newest first.
    private static func expenseLines(
        of blocks: [MovementBlock], in month: CalendarMonth, categories: CategoryTree,
        baseCurrency: String, untrackedCash: Set<UUID>, window: TrackingWindow
    ) -> [SummaryLine] {
        Tally(
            of: window.shown(live(blocks)), advances: Advances(blocks), categories: categories,
            period: Period(month: month)
        ) { block, split in
            !(split.kind == .expense && untrackedCash.contains(block.movement.accountID))
        }
        .lines(baseCurrency: baseCurrency)
    }

    /// One line per movement: a withdrawal and its fee are the same one.
    private static func joined(_ lines: [SummaryLine]) -> [SummaryLine] {
        Dictionary(grouping: lines, by: \.id).values.map { lines in
            lines.dropFirst().reduce(lines[0]) { one, other in
                SummaryLine(
                    block: one.block,
                    amount: sum([one.amount, other.amount], currency: one.amount.currency),
                    paid: sum([one.paid, other.paid], currency: one.paid.currency),
                    isProvisional: one.isProvisional || other.isProvisional,
                    accrual: one.accrual ?? other.accrual)
            }
        }
    }

    static func sum(_ amounts: [Money], currency: String) -> Money {
        try! Money(amounts.map(\.amount).reduce(0, +), currency: currency)
    }
}

/// A month day by day.
public struct MonthDays: Hashable, Sendable {
    public struct Day: Hashable, Sendable, Identifiable {
        public let day: CalendarDay
        /// Spent that day, positive when money went out.
        public let amount: Money
        /// The movements behind it, newest first.
        public let lines: [SummaryLine]

        public var id: CalendarDay { day }
    }

    public let month: CalendarMonth
    /// Every day of the month, in order.
    public let days: [Day]

    /// Spent from the 1st through the `number`th (all of it in a shorter month).
    public func spent(throughDay number: Int) -> Money {
        Summary.sum(
            days.prefix(max(number, 0)).map(\.amount), currency: days[0].amount.currency)
    }

    /// Spent through each day, in order: the month's pace.
    public var running: [Money] {
        var total = Decimal(0)
        return days.map { day in
            total += day.amount.amount
            return try! Money(total, currency: day.amount.currency)
        }
    }

    public subscript(day: CalendarDay) -> Day? { days.first { $0.day == day } }
}

/// What went out and came in in a month.
public struct MonthTotals: Hashable, Sendable, Identifiable {
    public let month: CalendarMonth
    public let expenses: Money
    /// How much of `expenses` I paid with meal vouchers.
    public let voucherExpenses: Money
    public let income: Money
    /// How much of `income` is meal vouchers.
    public let voucherIncome: Money
    /// Income minus spending, in real money only (`SpendingSummary.net`).
    public let net: Money

    public var id: CalendarMonth { month }
}

/// What I spent in one place in a month.
public struct MerchantTotal: Hashable, Sendable, Identifiable {
    /// The name without case and accents: what the movements are grouped by.
    public let key: String
    /// As the newest movement writes it.
    public let name: String
    public let amount: Money
    /// The movements behind it, newest first.
    public let lines: [SummaryLine]

    public var id: String { key }
}
