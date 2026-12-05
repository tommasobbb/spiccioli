import SpiccioliCore
import SwiftUI

/// One stretch of a `CategoryBar`: a colour and how much it weighs.
struct CategorySegment: Identifiable {
    let id: AnyHashable
    let color: Color
    let value: Decimal
}

/// "Dove sono andati": one bar split by category, each stretch as long as its share. The colours
/// are the category pastels (charts are the other place they may appear), with a thin white gap
/// so two pale neighbours stay apart.
struct CategoryBar: View {
    let segments: [CategorySegment]
    var height: CGFloat = 22

    var body: some View {
        let total = segments.reduce(Decimal.zero) { $0 + max($1.value, 0) }
        GeometryReader { proxy in
            let gaps = CGFloat(max(segments.count - 1, 0)) * Self.gap
            let width = max(proxy.size.width - gaps, 0)
            HStack(spacing: Self.gap) {
                ForEach(segments) { segment in
                    Rectangle()
                        .fill(segment.color)
                        .frame(width: width * Self.share(of: segment.value, in: total))
                }
            }
        }
        .frame(height: height)
        .background(Palette.fill)
        .clipShape(.capsule)
        .accessibilityHidden(true)  // the legend under it says the same in words
    }

    private static let gap: CGFloat = 2

    /// The segment's share of the bar, 0...1. Only a length on screen: money stays a Decimal.
    private static func share(of value: Decimal, in total: Decimal) -> CGFloat {
        guard total > 0, value > 0 else { return 0 }
        return CGFloat(NSDecimalNumber(decimal: value / total).doubleValue)
    }
}

/// A line of the legend under a `CategoryBar`: the category's small badge (or only its colour,
/// when every line shares one), its name, the amount.
struct LegendRow: View {
    let color: Color
    var look: CategoryLook?
    let title: String
    let amount: Money

    init(color: Color, title: String, amount: Money) {
        self.color = color
        self.title = title
        self.amount = amount
    }

    init(look: CategoryLook, title: String, amount: Money) {
        self.init(color: look.color, title: title, amount: amount)
        self.look = look
    }

    var body: some View {
        HStack(spacing: 10) {
            if let look {
                CategoryBadge(look: look, size: .small)
            } else {
                RoundedRectangle(cornerRadius: 4).fill(color).frame(width: 12, height: 12)
            }
            Text(title).lineLimit(1)
            Spacer(minLength: Spacing.small)
            MoneyText(money: amount).fontWeight(.bold)
        }
        .font(AppFont.text(14.5, relativeTo: .body))
        .foregroundStyle(Palette.ink)
        .padding(.vertical, 9)
        .contentShape(.rect)
    }
}
