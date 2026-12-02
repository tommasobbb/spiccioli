import Foundation

extension Summary {
    /// What `categoryID` (a top-level category or a subcategory; nil: "no category") cost in
    /// each of the last `months` months up to `month`, counted as the month's summary counts it.
    /// Only from the month of the first movement shown on: a new user sees no months the app
    /// knows nothing about, and is not compared with them; nor the months before `window`.
    public static func history(
        of blocks: [MovementBlock], categoryID: UUID?, endingIn month: CalendarMonth,
        months: Int = 6, categories: CategoryTree, baseCurrency: String,
        untrackedCash: Set<UUID> = [], window: TrackingWindow = .always
    ) -> CategoryHistory {
        let shown = shownMonths(of: blocks, endingIn: month, months: months, window: window)
        let totals = shown.map { shownMonth in
            let summary = spending(
                of: blocks, in: shownMonth, categories: categories, baseCurrency: baseCurrency,
                untrackedCash: untrackedCash, window: window)
            return CategoryHistory.Month(
                month: shownMonth,
                amount: summary.total(of: categoryID)?.amount
                    ?? (try! Money(0, currency: baseCurrency)))
        }
        return CategoryHistory(months: totals)
    }

    /// The last `months` months up to `month`, oldest first, only from the month of the first
    /// movement shown on (and always `month`).
    static func shownMonths(
        of blocks: [MovementBlock], endingIn month: CalendarMonth, months: Int,
        window: TrackingWindow
    ) -> [CalendarMonth] {
        let first = window.shown(live(blocks)).map(\.movement.date).min()
            .map(CalendarMonth.init(containing:))
        return (0..<months).reversed()
            .map { month.adding(months: -$0) }
            .filter { shownMonth in
                guard let first else { return shownMonth == month }
                return shownMonth >= first || shownMonth == month
            }
    }
}

/// A category's spending month by month, oldest first, the month looked at last.
public struct CategoryHistory: Hashable, Sendable {
    public struct Month: Hashable, Sendable, Identifiable {
        public let month: CalendarMonth
        /// Spending, positive when money went out (as `CategoryTotal`).
        public let amount: Money

        public var id: CalendarMonth { month }
    }

    public let months: [Month]

    /// The average of the months before the last one; nil when there are none.
    public var average: Money? {
        let before = months.dropLast()
        guard let currency = months.last?.amount.currency, !before.isEmpty else { return nil }
        let sum = before.map(\.amount.amount).reduce(0, +)
        return try! Money((sum / Decimal(before.count)).roundedToCents, currency: currency)
    }

    /// How much more (positive) or less (negative) the last month is than the average.
    public var changeFromAverage: Money? {
        guard let average, let last = months.last else { return nil }
        return try? last.amount.subtracting(average)
    }
}

extension SpendingSummary {
    /// The total of a top-level category or of a subcategory; nil when nothing was spent there.
    public func total(of categoryID: UUID?) -> CategoryTotal? {
        expenses.first { $0.categoryID == categoryID }
            ?? expenses.flatMap(\.children).first { $0.categoryID == categoryID }
    }
}
