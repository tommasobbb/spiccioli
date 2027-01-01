import SpiccioliCore
import SwiftUI

/// A day to open: the movements behind it.
struct SummaryDay: Hashable {
    let day: CalendarDay
}

/// The month as a calendar, Monday first: the more a day cost, the fuller its cobalt. Tapping a
/// day opens its movements.
struct CalendarCard: View {
    let model: SummaryModel

    private static let columns = Array(
        repeating: GridItem(.flexible(), spacing: 4), count: 7)
    private static let weekdays = ["L", "M", "M", "G", "V", "S", "D"]

    var body: some View {
        let month = model.days
        let largest = month.days.map(\.amount.amount).max() ?? 0
        let today = CalendarDay(Date())
        HomeSection(title: "Giorno per giorno") {
            LazyVGrid(columns: Self.columns, spacing: 4) {
                ForEach(Array(Self.weekdays.enumerated()), id: \.offset) { _, name in
                    Text(name)
                        .font(AppFont.text(11, weight: .bold, relativeTo: .caption2))
                        .foregroundStyle(Palette.muted)
                        .accessibilityHidden(true)
                }
                ForEach(0..<(month.month.firstDay.weekday - 1), id: \.self) { blank in
                    Color.clear.frame(height: 1).id("blank\(blank)")
                }
                ForEach(month.days) { day in
                    if day.lines.isEmpty {
                        cell(day, largest: largest, isToday: day.day == today)
                            .opacity(day.day > today ? 0.4 : 1)
                    } else {
                        let route = SummaryDay(day: day.day)
                        NavigationLink(value: route) {
                            cell(day, largest: largest, isToday: day.day == today)
                        }
                        .zoomSource(route, radius: 10, outset: 0)
                    }
                }
            }
        }
    }

    private func cell(_ day: MonthDays.Day, largest: Decimal, isToday: Bool) -> some View {
        let level = Self.level(of: day.amount.amount, in: largest)
        return Text("\(day.day.day)")
            .font(AppFont.text(13, weight: .bold, relativeTo: .footnote))
            .monospacedDigit()
            .foregroundStyle(level >= 3 ? Palette.onAccent : Palette.ink)
            .frame(maxWidth: .infinity, minHeight: 38)
            .background(Self.fill(level), in: .rect(cornerRadius: 10))
            .overlay {
                if isToday {
                    RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.ink, lineWidth: 2)
                }
            }
            .contentShape(.rect)
            .accessibilityElement()
            .accessibilityLabel(
                "\(day.day.startOfDay().formatted(.dateTime.day().month(.wide))), "
                    + day.amount.shown())
    }

    /// 0 (nothing) to 4, by square root: one very expensive day leaves the others apart.
    private static func level(of amount: Decimal, in largest: Decimal) -> Int {
        guard largest > 0, amount > 0 else { return 0 }
        let share = NSDecimalNumber(decimal: amount / largest).doubleValue.squareRoot()
        return min(Int(share * 4) + 1, 4)
    }

    private static func fill(_ level: Int) -> Color {
        switch level {
        case 0: Palette.fill
        case 1: Palette.accentSoft.opacity(0.6)
        case 2: Palette.accentSoft
        case 3: Palette.accent.opacity(0.75)
        default: Palette.accent
        }
    }
}

/// The movements of one day.
struct DayPage: View {
    let model: SummaryModel
    let day: CalendarDay

    var body: some View {
        let found = model.days(of: CalendarMonth(containing: day))[day]
        LinesPage(
            model: model,
            title: day.startOfDay().formatted(.dateTime.day().month(.wide)),
            caption: "Speso nel giorno",
            amount: found?.amount ?? .zero(model.summary.totalExpenses.currency),
            lines: found?.lines ?? [])
    }
}
