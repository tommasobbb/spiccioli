import SwiftUI

/// An amount typed in a white rounded field, digits in the display font, right-aligned, with
/// the currency after it. Decimal keypad on the iPhone.
struct AmountField: View {
    @Binding var text: String
    let currency: String
    var placeholder = "0"

    var body: some View {
        HStack(spacing: 4) {
            TextField(placeholder, text: $text)
                .multilineTextAlignment(.trailing)
                #if os(iOS)
                    .keyboardType(.decimalPad)
                #endif
            Text(Self.symbol(of: currency))
                .foregroundStyle(Palette.muted)
        }
        .font(AppFont.display(17, weight: .heavy).monospacedDigit())
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 12)
        .frame(width: 120, height: 42)
        .background(Palette.surface, in: .rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.ink.opacity(0.1)) }
    }

    /// "€" for EUR, "£" for GBP, the code when the locale has no symbol for it.
    static func symbol(of currency: String) -> String {
        (Locale.current as NSLocale).displayName(forKey: .currencySymbol, value: currency)
            ?? currency
    }
}

extension View {
    /// A text field's box: white, a hairline border, the small radius.
    func inputField(height: CGFloat) -> some View {
        textFieldStyle(.plain)
            .padding(.horizontal, Spacing.medium)
            .frame(height: height)
            .background(Palette.surface, in: .rect(cornerRadius: Radius.small))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.small)
                    .strokeBorder(Palette.ink.opacity(0.12))
            }
    }
}
