import Charts
import SpiccioliCore
import SwiftUI

/// Ritmo del mese: how much I had spent through each day, against the month before (dashed).
/// A few round lines behind it give the scale; the lines are named where they end, no legend.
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
            VStack(alignment: .leading, spacing: Spacing.medium) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        MoneyText(money: running[number - 1])
                            .font(AppFont.display(22, relativeTo: .title3).monospacedDigit())
                        Text("al \(number) \(model.month.shortName)").typeStyle(.caption)
                    }
                    if comparesBefore {
                        Text(
                            "\(Self.capitalized(model.previousMonthName)), allo stesso giorno: \(Text(before.spent(throughDay: number).shown()).bold())"
                        )
                        .typeStyle(.caption)
                    }
                }
                .accessibilityElement(children: .combine)
                chart(
                    Array(running.prefix(last)), previous: comparesBefore ? previous : [],
                    number: number,
                    dayCount: max(running.count, comparesBefore ? previous.count : 0),
                    showsToday: model.isCurrentMonth && touched == nil
                )
            }
            .card()
        }
        .onChange(of: model.month) { touched = nil }
    }

    private func chart(
        _ running: [Money], previous: [Money], number: Int, dayCount: Int, showsToday: Bool
    ) -> some View {
        let top = (running + previous).map(\.amount).max() ?? 0
        let currency = running.first?.currency ?? "EUR"
        let grid = AmountPrivacy.shared.isHidden ? [] : ChartGrid.lines(upTo: top, count: 3)
        return Chart {
            ForEach(grid, id: \.self) { line in
                RuleMark(y: .value("Griglia", Self.length(line)))
                    .foregroundStyle(Palette.hairline)
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: .top, alignment: .leading, spacing: 2) {
                        Text(Self.gridLabel(line, currency: currency))
                            .font(AppFont.text(11, weight: .medium, relativeTo: .caption2))
                            .foregroundStyle(Palette.muted)
                    }
            }
            ForEach(Array(previous.enumerated()), id: \.offset) { index, money in
                LineMark(
                    x: .value("Giorno", index + 1), y: .value("Speso", Self.length(money)),
                    series: .value("Mese", "prima")
                )
                .foregroundStyle(Palette.muted.opacity(0.45))
                .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 4]))
                .annotation(position: .bottom, alignment: .trailing, spacing: 4) {
                    if index == previous.count - 1 {
                        Text(model.previousMonthName)
                            .font(AppFont.text(11, weight: .bold, relativeTo: .caption2))
                            .foregroundStyle(Palette.muted)
                    }
                }
            }
            ForEach(Array(running.enumerated()), id: \.offset) { index, money in
                AreaMark(x: .value("Giorno", index + 1), y: .value("Speso", Self.length(money)))
                    .foregroundStyle(Palette.accentSoft.opacity(0.6))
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
            .symbol {
                Circle().fill(Palette.accentText)
                    .overlay(Circle().stroke(Palette.surface, lineWidth: 2.5))
                    .frame(width: 12, height: 12)
            }
            .annotation(position: .trailing, spacing: 4) {
                if showsToday {
                    Text("oggi")
                        .font(AppFont.text(11, weight: .bold, relativeTo: .caption2))
                        .foregroundStyle(Palette.accentText)
                }
            }
        }
        .chartXScale(domain: 1...max(dayCount, 2))
        .chartYScale(domain: 0...max(Self.length(top) * 1.08, 1))
        .chartXAxis {
            AxisMarks(values: [1, 15, dayCount]) { _ in
                AxisValueLabel().foregroundStyle(Palette.muted)
            }
        }
        .chartYAxis(.hidden)
        .chartXSelection(value: $touched)
        .frame(height: 150)
        .accessibilityHidden(true)  // the amounts above say the same
    }

    /// "1.000 €": a round line needs no cents.
    private static func gridLabel(_ line: Decimal, currency: String) -> String {
        "\(line.formatted(.number.precision(.fractionLength(0)))) \(AmountField.symbol(of: currency))"
    }

    /// "novembre" → "Novembre".
    private static func capitalized(_ name: String) -> String {
        name.prefix(1).uppercased() + name.dropFirst()
    }

    /// Only a height on screen: money stays a Decimal.
    private static func length(_ money: Money) -> Double { length(money.amount) }

    private static func length(_ amount: Decimal) -> Double {
        NSDecimalNumber(decimal: amount).doubleValue
    }
}
