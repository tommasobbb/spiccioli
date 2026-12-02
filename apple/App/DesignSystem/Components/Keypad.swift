import SpiccioliCore
import SwiftUI

/// The number pad of "Spesa rapida" and "Conta i contanti": 1–9, the separator, 0 and ⌫, in
/// white keys that turn soft cobalt while pressed. It edits an `AmountInput` (Core), so the
/// amount is a `Decimal` from the first key, never a Double. A hardware keyboard types too
/// (digits, "," or ".", delete).
struct Keypad: View {
    @Binding var input: AmountInput
    @FocusState private var focused: Bool

    private static let rows: [[AmountInput.Key]] = [
        [.digit(1), .digit(2), .digit(3)],
        [.digit(4), .digit(5), .digit(6)],
        [.digit(7), .digit(8), .digit(9)],
        [.separator, .digit(0), .delete],
    ]

    var body: some View {
        Grid(horizontalSpacing: Spacing.small, verticalSpacing: Spacing.small) {
            ForEach(Self.rows, id: \.self) { row in
                GridRow {
                    ForEach(row, id: \.self) { key in
                        Button {
                            input.press(key)
                        } label: {
                            label(of: key)
                        }
                        .buttonStyle(KeypadKeyStyle())
                    }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: input)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress(phases: .down) { press in
            guard let key = Self.key(for: press) else { return .ignored }
            input.press(key)
            return .handled
        }
        .onAppear { focused = true }
    }

    @ViewBuilder private func label(of key: AmountInput.Key) -> some View {
        switch key {
        case .digit(let value): Text(value, format: .number)
        case .separator: Text(Locale.current.decimalSeparator ?? ",")
        case .delete:
            Image(systemName: "delete.left").font(.system(size: 20, weight: .semibold))
                .accessibilityLabel("Cancella")
        }
    }

    private static func key(for press: KeyPress) -> AmountInput.Key? {
        if press.key == .delete || press.key == .deleteForward { return .delete }
        switch press.characters {
        case ",", ".": return .separator
        case let text where text.count == 1: return Int(text).map { .digit($0) }
        default: return nil
        }
    }
}

/// One key: white, a hairline border, soft cobalt while pressed.
private struct KeypadKeyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.small)
        configuration.label
            .font(AppFont.display(22, weight: .bold, relativeTo: .title2))
            .foregroundStyle(Palette.ink)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(configuration.isPressed ? Palette.accentSoft : Palette.surface, in: shape)
            .overlay { shape.strokeBorder(Palette.hairline) }
            .shadow(color: Palette.shadow.opacity(0.08), radius: 1, y: 1)
            .contentShape(shape)
    }
}

/// The amount being typed, big: whole units large, the separator and cents half size, a
/// blinking cobalt caret, then the currency. Grey "0" while nothing is typed.
struct TypingAmount: View {
    let input: AmountInput
    let currency: String
    var size: CGFloat = 60
    @State private var caretOn = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let big = AppFont.display(size, relativeTo: .largeTitle).monospacedDigit()
        let small = AppFont.display(size / 2, relativeTo: .largeTitle).monospacedDigit()
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text("\(Text(whole).font(big).tracking(-size * 0.04))\(Text(cents).font(small))")
                .foregroundStyle(input.isEmpty ? Palette.muted : Palette.ink)
            Capsule()
                .fill(Palette.accentText)
                .frame(width: 3, height: size * 0.7)
                .opacity(caretOn ? 1 : 0)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] }
            Text(" \(AmountField.symbol(of: currency))").font(small)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(input.decimal, format: .currency(code: currency)))
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.5).repeatForever()) { caretOn = false }
        }
    }

    /// "1.250": the whole units with the locale's grouping.
    private var whole: String {
        let digits = Decimal(string: input.integerPart.isEmpty ? "0" : input.integerPart) ?? 0
        return digits.formatted(.number.grouping(.automatic))
    }

    /// ",5" while typing the cents, "" before the separator.
    private var cents: String {
        guard let fraction = input.fraction else { return "" }
        return (Locale.current.decimalSeparator ?? ",") + fraction
    }
}

#Preview {
    @Previewable @State var input = AmountInput(Decimal(string: "12.5")!)
    VStack(spacing: 20) {
        TypingAmount(input: input, currency: "EUR")
        Keypad(input: $input)
    }
    .padding()
    .background(Palette.background)
}
