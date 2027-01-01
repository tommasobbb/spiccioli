import SpiccioliCore
import SwiftUI

/// An amount in its currency, with digits that line up.
struct MoneyText: View {
    enum Tone {
        /// Just the amount, in the surrounding font and colour (balances, totals, other currencies).
        case plain
        /// Money moving: negative in bold ink, positive in bold on a lime chip, with its sign.
        /// Never red or green.
        case flow
    }

    let money: Money
    var tone = Tone.plain

    var body: some View {
        switch tone {
        case .plain:
            Text(money.shown()).monospacedDigit().accessibilityLabel(spoken)
        case .flow:
            let text = Text(money.shown(signed: true))
                .monospacedDigit()
                .fontWeight(.bold)
            if money.amount > 0 {
                text
                    .accessibilityLabel(spoken)
                    .foregroundStyle(Palette.onPositiveTint)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Palette.positiveTint, in: .rect(cornerRadius: 7))
            } else {
                text.accessibilityLabel(spoken).foregroundStyle(Palette.ink)
            }
        }
    }

    private var spoken: String {
        AmountPrivacy.shared.isHidden
            ? AmountPrivacy.spokenMask : money.shown(signed: tone == .flow)
    }
}

/// The big number of a screen: whole units large, the rest (",50 €") half size, digits that line
/// up. When it changes (another month) only the digits that differ roll. Shows the amount as
/// given: pass the magnitude when the sign is said elsewhere.
struct HeroAmount: View {
    let money: Money
    var size: CGFloat = 58
    /// "+30,00 €" / "−68,40 €": money that moved, sign always shown.
    var signed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let (whole, rest) = Self.parts(of: money, signed: signed)
        let big = AppFont.display(size, relativeTo: .largeTitle).monospacedDigit()
        let small = AppFont.display(size / 2, relativeTo: .largeTitle).monospacedDigit()
        // Digits sit close together; the dots of a hidden amount would touch.
        let tracking = size * (AmountPrivacy.shared.isHidden ? 0.04 : -0.04)
        Text("\(Text(whole).font(big).tracking(tracking))\(Text(rest).font(small))")
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .contentTransition(
                .numericText(value: NSDecimalNumber(decimal: money.amount).doubleValue)
            )
            .animation(reduceMotion ? nil : .snappy, value: money)
            .accessibilityLabel(
                AmountPrivacy.shared.isHidden ? AmountPrivacy.spokenMask : money.shown())
    }

    /// "1.284,50 €" → ("1.284", ",50 €"): split at the locale's decimal separator.
    static func parts(of money: Money, signed: Bool = false) -> (String, String) {
        if AmountPrivacy.shared.isHidden {
            return (AmountPrivacy.mask, "\u{A0}\(AmountField.symbol(of: money.currency))")
        }
        let formatted = money.shown(signed: signed)
        let separator = Locale.current.decimalSeparator ?? ","
        guard let range = formatted.range(of: separator, options: .backwards) else {
            return (formatted, "")
        }
        return (String(formatted[..<range.lowerBound]), String(formatted[range.lowerBound...]))
    }
}
