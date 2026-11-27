import Foundation

/// An amount being typed on a keypad, key by key: "12,5" while I type, `12.5` as a `Decimal`.
///
/// It only ever holds what a keypad can produce, so it is always a valid number: no sign (the
/// screen says whether it is an outflow), at most `maxIntegerDigits` digits before the separator
/// and two after it, one separator, no leading zeros. Never floating point.
public struct AmountInput: Hashable, Sendable {
    public enum Key: Hashable, Sendable {
        case digit(Int)
        case separator
        case delete
    }

    public static let maxIntegerDigits = 7
    public static let maxFractionDigits = 2

    /// The digits before the separator, without leading zeros ("0" alone is fine); "" when
    /// nothing is typed yet.
    public private(set) var integerPart = ""
    /// The digits after the separator; nil while the separator has not been typed.
    public private(set) var fraction: String?

    public init() {}

    /// Starts from an amount, e.g. to edit one already typed. Keeps at most two decimals.
    public init(_ amount: Decimal) {
        let text = abs(amount).formatted(
            .number.grouping(.never).precision(.fractionLength(0...Self.maxFractionDigits))
                .locale(Locale(identifier: "en_US_POSIX")))
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        integerPart = parts[0] == "0" ? "" : String(parts[0].prefix(Self.maxIntegerDigits))
        fraction = parts.count > 1 ? String(parts[1]) : nil
    }

    public var isEmpty: Bool { integerPart.isEmpty && fraction == nil }

    /// The amount typed so far; zero when nothing is typed.
    public var decimal: Decimal {
        Decimal(string: canonical, locale: Locale(identifier: "en_US_POSIX")) ?? 0
    }

    /// "12.5", "0.05", "0": the amount with a dot, as `Money(parsing:)` and the API want it.
    public var canonical: String {
        let integer = integerPart.isEmpty ? "0" : integerPart
        guard let fraction, !fraction.isEmpty else { return integer }
        return "\(integer).\(fraction)"
    }

    public mutating func press(_ key: Key) {
        switch key {
        case .digit(let value):
            guard (0...9).contains(value) else { return }
            type(Character(String(value)))
        case .separator:
            if fraction == nil { fraction = "" }
        case .delete:
            delete()
        }
    }

    private mutating func type(_ digit: Character) {
        if let fraction {
            guard fraction.count < Self.maxFractionDigits else { return }
            self.fraction = fraction + String(digit)
        } else {
            // A lone "0" is a real count (an empty wallet); the next digit replaces it.
            if integerPart == "0" {
                integerPart = String(digit)
                return
            }
            guard integerPart.count < Self.maxIntegerDigits else { return }
            integerPart.append(digit)
        }
    }

    private mutating func delete() {
        if let fraction {
            self.fraction = fraction.isEmpty ? nil : String(fraction.dropLast())
        } else if !integerPart.isEmpty {
            integerPart.removeLast()
        }
    }
}
