import Charts
import SpiccioliCore
import SwiftUI

/// Ritmo del mese: how much I had spent through each day, against the month before (dashed),
/// from edge to edge of the sheet. A few round lines behind it give the scale; the lines are
/// named where they end, no legend. Touch or drag to read a day on the line above.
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
                // One line, short while a finger is on the chart, so nothing below moves.
                HStack(spacing: Spacing.medium) {
                    if touched != nil {
                        figure("\(number) \(model.month.abbreviatedName)", running[number - 1])
                        if comparesBefore {
                            figure(model.previousMonthName, before.spent(throughDay: number))
                        }
                    } else if comparesBefore {
                        // The month's own total is the Home's big number already.
                        figure(
                            "\(Self.capitalized(model.previousMonthName)), stesso giorno",
                            before.spent(throughDay: number))
                    } else {
                        figure("Al \(number) \(model.month.shortName)", running[number - 1])
                    }
                }
                .accessibilityElement(children: .combine)
                chart(
                    Array(running.prefix(last)), previous: comparesBefore ? previous : [],
                    number: number,
                    dayCount: max(running.count, comparesBefore ? previous.count : 0),
                    showsToday: model.isCurrentMonth && touched == nil
                )
                .padding(.horizontal, -Spacing.screen)
            }
        }
        .onChange(of: model.month) { touched = nil }
    }

    /// "Novembre, stesso giorno **1.194,43 €**".
    private func figure(_ title: String, _ money: Money) -> some View {
        Text("\(title) \(Text(money.shown()).bold().foregroundStyle(Palette.ink))")
            .typeStyle(.caption)
            .monospacedDigit()
            .lineLimit(1).minimumScaleFactor(0.7)
    }

    private func chart(
        _ running: [Money], previous: [Money], number: Int, dayCount: Int, showsToday: Bool
    ) -> some View {
        let top = (running + previous).map(\.amount).max() ?? 0
        let currency = running.first?.currency ?? "EUR"
        // Both lines leave from nothing at the edge of the screen: day 0.
        let nothing = [Money.zero(currency)]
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
                            .padding(.leading, Spacing.screen)
                    }
            }
            ForEach(
                Array((previous.isEmpty ? [] : nothing + previous).enumerated()), id: \.offset
            ) { day, money in
                LineMark(
                    x: .value("Giorno", day), y: .value("Speso", Self.length(money)),
                    series: .value("Mese", "prima")
                )
                .foregroundStyle(Palette.muted.opacity(0.45))
                .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 4]))
                .annotation(position: .bottom, alignment: .trailing, spacing: 4) {
                    if day == previous.count {
                        Text(model.previousMonthName)
                            .font(AppFont.text(11, weight: .bold, relativeTo: .caption2))
                            .foregroundStyle(Palette.muted)
                            .padding(.trailing, Spacing.screen)
                    }
                }
            }
            ForEach(Array((nothing + running).enumerated()), id: \.offset) { day, money in
                AreaMark(x: .value("Giorno", day), y: .value("Speso", Self.length(money)))
                    .foregroundStyle(Palette.accentSoft.opacity(0.6))
            }
            ForEach(Array((nothing + running).enumerated()), id: \.offset) { day, money in
                LineMark(
                    x: .value("Giorno", day), y: .value("Speso", Self.length(money)),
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
            // Before the dot in the last days, or it would leave the screen.
            .annotation(position: number > dayCount - 4 ? .leading : .trailing, spacing: 4) {
                if showsToday {
                    Text("oggi")
                        .font(AppFont.text(11, weight: .bold, relativeTo: .caption2))
                        .foregroundStyle(Palette.accentText)
                }
            }
        }
        // Room for half the dot after the last day.
        .chartXScale(domain: 0...max(dayCount, 2), range: .plotDimension(endPadding: 8))
        .chartYScale(domain: 0...max(Self.length(top) * 1.08, 1))
        .chartXAxis {
            AxisMarks(values: [7, 14, 21, 28]) { _ in  // the first and last day are at the edges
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
