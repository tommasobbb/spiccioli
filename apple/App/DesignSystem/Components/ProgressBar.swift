import SwiftUI

/// A lime bar on a faint track: how much of something came back.
struct ProgressBar: View {
    /// 0 to 1.
    let value: Double

    var body: some View {
        Capsule().fill(Palette.fill)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule().fill(Palette.positive)
                        .frame(width: proxy.size.width * max(0, min(1, value)))
                }
            }
            .frame(height: 8)
            .accessibilityValue(Text(value, format: .percent.precision(.fractionLength(0))))
    }
}
