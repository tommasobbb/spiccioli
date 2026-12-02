import Charts
import SpiccioliCore
import SwiftUI

/// Ritmo del mese: how much I had spent through each day, against the month before (dashed).
/// Touch or drag to read a day.
struct PaceCard: View {
    let model: SummaryModel
    @State private var touched: Int?

    var body: some View {
        let days = model.days
        let before = model.days(of: model.month.previous)
        let running = days.running
        // This month stops today: the line does not run flat into days still to come.
        let last =
            model.isCurrentMonth ? min(CalendarDay(Date()).day, running.count) : running.count
        let previous = before.running
        let comparesBefore = (previous.last?.amount ?? 0) > 0
        let number = min(max(touched ?? last, 1), last)
        HomeSection(title: "Ritmo del mese") {
            VStack(alignment: .leading, spacing: Spacing.small) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Al \(number) \(model.month.shortName)").typeStyle(.caption)
                        MoneyText(money: running[number - 1])
                            .font(AppFont.text(20, weight: .bold, relativeTo: .title3))
                    }
                    Spacer()
                    if comparesBefore {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("Al \(min(number, previous.count)) \(model.previousMonthName)")
                                .typeStyle(.caption)
                            MoneyText(money: before.spent(throughDay: number))
                                .font(AppFont.text(15, weight: .bold))
                                .foregroundStyle(Palette.muted)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
                chart(
                    Array(running.prefix(last)), previous: comparesBefore ? previous : [],
                    number: number,
                    dayCount: max(running.count, comparesBefore ? previous.count : 0)
                )
            }
            .card()
        }
        .onChange(of: model.month) { touched = nil }
    }

    private func chart(_ running: [Money], previous: [Money], number: Int, dayCount: Int)
        -> some View
    {
        Chart {
            ForEach(Array(previous.enumerated()), id: \.offset) { index, money in
                LineMark(
                    x: .value("Giorno", index + 1), y: .value("Speso", Self.length(money)),
                    series: .value("Mese", "prima")
                )
                .foregroundStyle(Palette.muted.opacity(0.6))
                .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 4]))
            }
            ForEach(Array(running.enumerated()), id: \.offset) { index, money in
                LineMark(
                    x: .value("Giorno", index + 1), y: .value("Speso", Self.length(money)),
                    series: .value("Mese", "questo")
                )
                .foregroundStyle(Palette.accentText)
                .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            }
            PointMark(
                x: .value("Giorno", number), y: .value("Speso", Self.length(running[number - 1]))
            )
            .foregroundStyle(Palette.accentText)
            .symbolSize(70)
        }
        .chartXScale(domain: 1...max(dayCount, 2))
        .chartXAxis {
            AxisMarks(values: [1, 8, 15, 22, 29]) { _ in
                AxisValueLabel().foregroundStyle(Palette.muted)
            }
        }
        .chartYAxis(.hidden)
        .chartXSelection(value: $touched)
        .frame(height: 130)
        .accessibilityHidden(true)  // the two amounts above say the same
    }

    /// Only a height on screen: money stays a Decimal.
    private static func length(_ money: Money) -> Double {
        NSDecimalNumber(decimal: money.amount).doubleValue
    }
}
