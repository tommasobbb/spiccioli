import Foundation
import SpiccioliCore

// The only place where an amount becomes text, so "Nascondi importi" hides them all. The fields
// where an amount is typed (AmountField, Keypad) do not pass here: they stay readable.

extension Money {
    /// "−68,40 €", or "•••• €" when amounts are hidden (without the sign).
    @MainActor
    func shown(signed: Bool = false, wholeUnits: Bool = false) -> String {
        amount.shown(in: currency, signed: signed, wholeUnits: wholeUnits)
    }
}

extension Decimal {
    /// As `Money.shown`, for an amount not yet a `Money`.
    @MainActor
    func shown(in currency: String, signed: Bool = false, wholeUnits: Bool = false) -> String {
        if AmountPrivacy.shared.isHidden {
            return "\(AmountPrivacy.mask)\u{A0}\(AmountField.symbol(of: currency))"
        }
        var style = Decimal.FormatStyle.Currency(code: currency)
        if signed { style = style.sign(strategy: .always()) }
        if wholeUnits { style = style.precision(.fractionLength(0)) }
        return formatted(style)
    }
}
