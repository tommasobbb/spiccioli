import Foundation

// The Movimenti list: movements grouped by payment day, filtered by account and by what I
// search, each day with its total. Pure: the screen only shows what this returns.

public enum MovementList {
    /// One day of the list: its movements, in the order given, and what they add up to.
    public struct Day: Hashable, Sendable, Identifiable {
        public let date: CalendarDay
        public let blocks: [MovementBlock]
        /// The day's movements in the base currency, transfers between my accounts left out
        /// (money that only moved is neither spent nor earned). Refunds count.
        public let total: Money

        public var id: CalendarDay { date }
    }

    /// The days of `blocks`, newest first; within a day the blocks keep their order (the store
    /// gives them newest first). `account` keeps one account's movements; `search` keeps those
    /// whose title, counterparty or description contains it (case and accents aside), or whose
    /// amount it is when it is a number.
    public static func days(of blocks: [MovementBlock], account: UUID?, search: String)
        -> [Day]
    {
        let query = Query(search)
        let kept = blocks.filter { block in
            (account == nil || block.movement.accountID == account) && query.matches(block)
        }
        return Dictionary(grouping: kept, by: \.movement.date)
            .sorted { $0.key > $1.key }
            .map { date, blocks in Day(date: date, blocks: blocks, total: total(of: blocks)) }
    }

    /// An account's latest movements, newest day first as in the list, and how many it has in
    /// all (the account detail shows a few and links to the rest).
    public static func recent(of blocks: [MovementBlock], account: UUID, limit: Int)
        -> (blocks: [MovementBlock], count: Int)
    {
        let all = days(of: blocks, account: account, search: "").flatMap(\.blocks)
        return (Array(all.prefix(limit)), all.count)
    }

    /// The sum in the base currency of every split that is not a transfer.
    static func total(of blocks: [MovementBlock]) -> Money {
        let currency = blocks.first?.movement.baseAmount.currency ?? "EUR"
        let sum = blocks.reduce(Decimal(0)) { sum, block in
            sum + counted(block)
        }
        return (try? Money(sum, currency: currency)) ?? (try! Money(0, currency: "EUR"))
    }

    /// What a block adds to its day: its splits in the base currency, transfers left out; the
    /// whole movement while it has no splits.
    private static func counted(_ block: MovementBlock) -> Decimal {
        guard !block.splits.isEmpty else { return block.movement.baseAmount.amount }
        return block.splits.filter { $0.kind != .transfer }
            .reduce(Decimal(0)) { $0 + Advances.baseAmount(of: $1, in: block.movement) }
    }

    /// What I typed in the search field.
    struct Query {
        let text: String
        /// "68,40" → 68.40; "68" → 68 (then it matches 68,40 too).
        let number: Decimal?
        let hasDecimals: Bool

        init(_ search: String) {
            text = Rule.folded(search.trimmingCharacters(in: .whitespacesAndNewlines))
            let digits = text.filter { !"€+-−".contains($0) }
                .trimmingCharacters(in: .whitespaces)
            let normalized = digits.replacingOccurrences(of: ",", with: ".")
            let isNumber =
                !normalized.isEmpty
                && normalized.allSatisfy { $0.isASCII && ($0.isNumber || $0 == ".") }
                && normalized.filter { $0 == "." }.count <= 1
            number = isNumber ? Decimal(string: normalized, locale: Locale(identifier: "en")) : nil
            hasDecimals = normalized.contains(".")
        }

        func matches(_ block: MovementBlock) -> Bool {
            guard !text.isEmpty else { return true }
            let movement = block.movement
            let texts = [movement.title, movement.counterparty, movement.description]
            if texts.contains(where: { $0.map(Rule.folded)?.contains(text) ?? false }) {
                return true
            }
            guard let number else { return false }
            let amounts = [movement.amount, movement.originalAmount, movement.baseAmount]
            return amounts.contains { money in
                guard let size = money.map({ abs($0.amount) }) else { return false }
                return hasDecimals ? size == number : whole(size) == number
            }
        }

        private func whole(_ value: Decimal) -> Decimal {
            var value = value
            var rounded = Decimal()
            NSDecimalRound(&rounded, &value, 0, .down)
            return rounded
        }
    }
}
