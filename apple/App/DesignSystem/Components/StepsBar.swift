import SwiftUI

/// Where I am in a run of steps (the weekly ritual): one short bar per step, the ones done in
/// ink, the current one orange, the rest faint, then "3/5".
struct StepsBar: View {
    /// 1-based.
    let number: Int
    let total: Int

    var body: some View {
        HStack(spacing: Spacing.small) {
            HStack(spacing: 6) {
                ForEach(1...max(total, 1), id: \.self) { step in
                    RoundedRectangle(cornerRadius: 4)
                        .fill(color(of: step))
                        .frame(height: 8)
                }
            }
            Text("\(number)/\(total)")
                .font(AppFont.text(13, weight: .bold, relativeTo: .footnote))
                .monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Passo \(number) di \(total)"))
    }

    private func color(of step: Int) -> Color {
        if step < number { return Palette.ink }
        if step == number { return Palette.attention }
        return Palette.ink.opacity(0.12)
    }
}
