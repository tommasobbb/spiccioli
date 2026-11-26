import SpiccioliCore
import SwiftUI

/// An amount in its currency, with digits that line up.
struct MoneyText: View {
    enum Tone {
        /// Just the amount, in the surrounding font and colour (balances, totals, other currencies).
        case plain
        /// Money moving: negative in bold ink, positive in bold ink on a lime chip, with its sign.
        /// Never red or green.
        case flow
    }

    let money: Money
    var tone = Tone.plain

    var body: some View {
        switch tone {
        case .plain:
            Text(money.amount, format: .currency(code: money.currency)).monospacedDigit()
        case .flow:
            let text = Text(
                money.amount, format: .currency(code: money.currency).sign(strategy: .always())
            )
            .monospacedDigit()
            .fontWeight(.bold)
            .foregroundStyle(Palette.ink)
            if money.amount > 0 {
                text
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Palette.positive, in: .rect(cornerRadius: 7))
            } else {
                text
            }
        }
    }
}

/// The big number of a hero card: whole units large, the rest (",50 €") half size, digits that
/// line up. Shows the amount as given: pass the magnitude when the sign is said elsewhere.
struct HeroAmount: View {
    let money: Money
    var size: CGFloat = 58

    var body: some View {
        let (whole, rest) = Self.parts(of: money)
        let big = AppFont.display(size, relativeTo: .largeTitle).monospacedDigit()
        let small = AppFont.display(size / 2, relativeTo: .largeTitle).monospacedDigit()
        Text("\(Text(whole).font(big).tracking(-size * 0.04))\(Text(rest).font(small))")
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .accessibilityLabel(Text(money.amount, format: .currency(code: money.currency)))
    }

    /// "1.284,50 €" → ("1.284", ",50 €"): split at the locale's decimal separator.
    static func parts(of money: Money, locale: Locale = .current) -> (String, String) {
        let formatted = money.amount.formatted(.currency(code: money.currency).locale(locale))
        let separator = locale.decimalSeparator ?? ","
        guard let range = formatted.range(of: separator, options: .backwards) else {
            return (formatted, "")
        }
        return (String(formatted[..<range.lowerBound]), String(formatted[range.lowerBound...]))
    }
}
