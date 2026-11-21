import Foundation

/// Errors raised when building or combining `Money` values.
public enum MoneyError: Error, Equatable, Sendable {
    case invalidCurrency(String)
    case invalidAmount(String)
    case currencyMismatch(String, String)
}

/// An exact, signed amount of money in a currency.
///
/// Rules (decision log, 2026-11-21):
/// - never floating point: `amount` is a `Decimal`;
/// - signed: negative means money leaving the account;
/// - in JSON the amount travels as a string (`"-32.10"`), never as a number,
///   because `JSONDecoder` reads `Decimal` through `Double` and loses precision.
public struct Money: Hashable, Sendable {
    public let amount: Decimal
    /// ISO 4217 code, e.g. "EUR".
    public let currency: String

    public init(_ amount: Decimal, currency: String) throws(MoneyError) {
        guard currency.wholeMatch(of: /[A-Z]{3}/) != nil else {
            throw .invalidCurrency(currency)
        }
        self.init(unchecked: amount, currency: currency)
    }

    /// Builds a value from a decimal string such as `"-32.10"` (dot as separator).
    public init(parsing amount: String, currency: String) throws(MoneyError) {
        // Decimal(string:) accepts a valid prefix ("12abc" -> 12): validate the whole string first.
        guard amount.wholeMatch(of: /-?\d+(\.\d+)?/) != nil,
            let value = Decimal(string: amount, locale: Locale(identifier: "en_US_POSIX"))
        else {
            throw .invalidAmount(amount)
        }
        try self.init(value, currency: currency)
    }

    private init(unchecked amount: Decimal, currency: String) {
        self.amount = amount
        self.currency = currency
    }

    public var isNegative: Bool { amount < 0 }

    public func adding(_ other: Money) throws(MoneyError) -> Money {
        try requireSameCurrency(as: other)
        return Money(unchecked: amount + other.amount, currency: currency)
    }

    public func subtracting(_ other: Money) throws(MoneyError) -> Money {
        try requireSameCurrency(as: other)
        return Money(unchecked: amount - other.amount, currency: currency)
    }

    public static prefix func - (money: Money) -> Money {
        Money(unchecked: -money.amount, currency: money.currency)
    }

    private func requireSameCurrency(as other: Money) throws(MoneyError) {
        guard other.currency == currency else {
            throw .currencyMismatch(currency, other.currency)
        }
    }
}

extension Money: Codable {
    private enum CodingKeys: String, CodingKey {
        case amount, currency
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Decoding a String fails with `typeMismatch` if the JSON holds a number.
        let amount = try container.decode(String.self, forKey: .amount)
        let currency = try container.decode(String.self, forKey: .currency)
        try self.init(parsing: amount, currency: currency)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(amount.description, forKey: .amount)
        try container.encode(currency, forKey: .currency)
    }
}
