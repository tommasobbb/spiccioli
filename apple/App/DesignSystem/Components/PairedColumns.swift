import SwiftUI

/// Two columns side by side: what came in (lime) and what went out (cobalt).
struct PairedColumn: Identifiable {
    let id: AnyHashable
    /// "nov".
    let label: String
    let income: Decimal
    let spending: Decimal
}

/// Income and spending of a few months, all against the largest of them. The month looked at is
/// the bold one; tapping a month looks at it.
struct PairedColumns: View {
    let columns: [PairedColumn]
    let highlighted: AnyHashable
    var height: CGFloat = 96
    let onTap: (AnyHashable) -> Void

    var body: some View {
        let largest = columns.flatMap { [$0.income, $0.spending] }.max() ?? 0
        HStack(alignment: .bottom, spacing: columns.count > 6 ? 4 : 10) {
            ForEach(columns) { column in
                let isHighlighted = column.id == highlighted
                Button {
                    onTap(column.id)
                } label: {
                    VStack(spacing: 6) {
                        HStack(alignment: .bottom, spacing: 2) {
                            bar(column.income, largest, Palette.positive)
                            bar(column.spending, largest, Palette.accent)
                        }
                        .opacity(isHighlighted ? 1 : 0.55)
                        Text(column.label)
                            .font(
                                AppFont.text(
                                    11, weight: isHighlighted ? .bold : .medium,
                                    relativeTo: .caption2)
                            )
                            .foregroundStyle(isHighlighted ? Palette.ink : Palette.muted)
                            .lineLimit(1).minimumScaleFactor(0.6)
                    }
                    .frame(minWidth: 0, maxWidth: .infinity)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isHighlighted ? .isSelected : [])
            }
        }
    }

    private func bar(_ value: Decimal, _ largest: Decimal, _ color: Color) -> some View {
        UnevenRoundedRectangle(
            topLeadingRadius: 6, bottomLeadingRadius: 3, bottomTrailingRadius: 3,
            topTrailingRadius: 6
        )
        .fill(color)
        .frame(maxWidth: 22)
        .frame(height: max(height * Self.share(of: value, in: largest), 4))
    }

    /// Only a length on screen: money stays a Decimal.
    private static func share(of value: Decimal, in largest: Decimal) -> CGFloat {
        guard largest > 0, value > 0 else { return 0 }
        return CGFloat(NSDecimalNumber(decimal: value / largest).doubleValue)
    }
}
