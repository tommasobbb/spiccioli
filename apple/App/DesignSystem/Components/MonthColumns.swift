import SwiftUI

/// One column of `MonthColumns`: the month's short name and how much.
struct MonthColumn: Identifiable {
    let id: AnyHashable
    /// "nov".
    let label: String
    let value: Decimal
}

/// A few months side by side, each column as tall as its value against the largest, the whole
/// number above it: the past in cobalt-soft, the last month (the one looked at) in cobalt.
/// `highlighted` is another column to put forward; with `onTap` the columns are buttons. More than
/// six columns have room for one number, the highlighted one's.
struct MonthColumns: View {
    /// What the columns stand on.
    enum Ground {
        /// The surface: cobalt-soft columns, one in cobalt.
        case surface
        /// A category's upper floor: pale columns, one in ink.
        case floor
        /// A cobalt card (the days of a week): faint white columns with no number, the largest in
        /// lime.
        case accent
    }

    let columns: [MonthColumn]
    var height: CGFloat = 96
    var ground = Ground.surface
    var highlighted: AnyHashable?
    var onTap: ((AnyHashable) -> Void)?

    var body: some View {
        let largest = columns.map(\.value).max() ?? 0
        let highlighted =
            ground == .accent
            ? columns.first { $0.value == largest && largest > 0 }?.id
            : self.highlighted ?? columns.last?.id
        HStack(alignment: .bottom, spacing: columns.count > 6 ? 4 : 10) {
            ForEach(columns) { column in
                if let onTap {
                    Button {
                        onTap(column.id)
                    } label: {
                        view(of: column, largest: largest, highlighted: highlighted)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                } else {
                    view(of: column, largest: largest, highlighted: highlighted)
                }
            }
        }
    }

    private func view(of column: MonthColumn, largest: Decimal, highlighted: AnyHashable?)
        -> some View
    {
        let isHighlighted = column.id == highlighted
        return VStack(spacing: 6) {
            if ground != .accent {
                // Always there, so the columns stay aligned; more than six are too thin
                // for a number each.
                Text(Self.whole(column.value))
                    .font(AppFont.text(10.5, weight: .bold, relativeTo: .caption2))
                    .monospacedDigit()
                    .foregroundStyle(Palette.ink)
                    .fixedSize()
                    .frame(minWidth: 0, maxWidth: .infinity)
                    .opacity(columns.count <= 6 || isHighlighted ? 1 : 0)
            }
            UnevenRoundedRectangle(
                topLeadingRadius: 8, bottomLeadingRadius: 4, bottomTrailingRadius: 4,
                topTrailingRadius: 8
            )
            .fill(fill(highlighted: isHighlighted))
            .frame(height: max(height * Self.share(of: column.value, in: largest), 4))
            Text(column.label)
                .font(AppFont.text(11, weight: .bold, relativeTo: .caption2))
                .foregroundStyle(labelColor)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(minWidth: 0, maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func fill(highlighted: Bool) -> Color {
        switch (ground, highlighted) {
        case (.surface, true): Palette.accent
        case (.surface, false): Palette.accentSoft
        case (.floor, true): Palette.ink
        case (.floor, false): Palette.onFloor
        case (.accent, true): Palette.positive
        case (.accent, false): Palette.onAccent.opacity(0.35)
        }
    }

    private var labelColor: Color {
        switch ground {
        case .surface: Palette.muted
        case .floor: Palette.ink
        case .accent: Palette.onAccent
        }
    }

    /// "214": the column says the size, the card's big number says the cents.
    private static func whole(_ value: Decimal) -> String {
        AmountPrivacy.shared.isHidden
            ? AmountPrivacy.mask : value.formatted(.number.precision(.fractionLength(0)))
    }

    /// The column's height as a share of the largest, 0...1. Only a length on screen: money
    /// stays a Decimal.
    private static func share(of value: Decimal, in largest: Decimal) -> CGFloat {
        guard largest > 0, value > 0 else { return 0 }
        return CGFloat(NSDecimalNumber(decimal: value / largest).doubleValue)
    }
}
