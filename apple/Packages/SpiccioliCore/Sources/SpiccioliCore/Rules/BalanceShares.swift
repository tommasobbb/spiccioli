import Foundation

/// Tu's balance card: the accounts that hold the most, each with its part of what they hold
/// together. Only balances in one currency compare; the others sit on a line of their own.
public enum BalanceShares {
    public struct Share: Hashable, Sendable {
        public let accountID: UUID
        public let balance: Money
        /// 0 to 1: the balance against the sum of the positive ones. A debt (a credit card in
        /// the red) holds nothing: 0.
        public let fraction: Decimal
    }

    /// The `limit` largest balances in `currency`, largest first (ties by id, so the order never
    /// jumps between two renders).
    public static func largest(
        _ balances: [UUID: Money], currency: String, limit: Int
    ) -> [Share] {
        let same = balances.filter { $0.value.currency == currency }
        let held = same.values.reduce(Decimal(0)) { $0 + max($1.amount, 0) }
        return
            same
            .sorted { first, second in
                first.value.amount == second.value.amount
                    ? first.key.uuidString < second.key.uuidString
                    : first.value.amount > second.value.amount
            }
            .prefix(max(limit, 0))
            .map { id, balance in
                Share(
                    accountID: id, balance: balance,
                    fraction: held > 0 ? max(balance.amount, 0) / held : 0)
            }
    }
}
