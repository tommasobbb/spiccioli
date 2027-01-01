import SpiccioliCore
import SwiftUI

/// Andamento: what I spent in each of the last months. Tapping a column looks at that month.
struct MonthTrendCard: View {
    let model: SummaryModel
    let months: Int

    var body: some View {
        let totals = model.months(months)
        HomeSection(title: "Andamento") {
            VStack(alignment: .leading, spacing: Spacing.medium) {
                if totals.count > 1 {
                    MonthColumns(
                        columns: totals.map {
                            MonthColumn(
                                id: $0.month, label: $0.month.abbreviatedName,
                                value: $0.expenses.amount)
                        },
                        highlighted: model.month
                    ) { tapped in
                        guard let month = tapped.base as? CalendarMonth else { return }
                        withAnimation(.snappy) { model.month = month }
                    }
                } else {
                    OneMonthOnly()
                }
            }
            .card()
        }
    }
}

/// Entrate e uscite: what came in and went out in each of the last months, and what is left of
/// the month looked at.
struct IncomeAndSpendingCard: View {
    let model: SummaryModel
    let months: Int

    var body: some View {
        let totals = model.months(months)
        HomeSection(title: "Entrate e uscite") {
            VStack(alignment: .leading, spacing: Spacing.medium) {
                if let shown = totals.first(where: { $0.month == model.month }) {
                    HStack(alignment: .top, spacing: Spacing.medium) {
                        figure("Entrate", shown.income, dot: Palette.positive)
                        figure("Uscite", shown.expenses, dot: Palette.accent)
                        if shown.net.isNegative {
                            figure("Speso in più", -shown.net, dot: nil)
                        } else {
                            figure("Ti restano", shown.net, dot: nil)
                        }
                    }
                    if let note = vouchersNote(
                        income: shown.voucherIncome, expenses: shown.voucherExpenses)
                    {
                        Text("\(note). Non contano in quello che ti resta.").typeStyle(.caption)
                    }
                }
                if totals.count > 1 {
                    PairedColumns(
                        columns: totals.map {
                            PairedColumn(
                                id: $0.month, label: $0.month.abbreviatedName,
                                income: $0.income.amount, spending: $0.expenses.amount)
                        },
                        highlighted: model.month
                    ) { tapped in
                        guard let month = tapped.base as? CalendarMonth else { return }
                        withAnimation(.snappy) { model.month = month }
                    }
                } else {
                    OneMonthOnly()
                }
            }
            .card()
        }
    }

    private func figure(_ title: String, _ money: Money, dot: Color?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                if let dot { Circle().fill(dot).frame(width: 8, height: 8) }
                Text(title).typeStyle(.caption)
            }
            Text(money.shown(wholeUnits: true))
                .font(AppFont.text(17, weight: .bold, relativeTo: .headline))
                .monospacedDigit()
                .foregroundStyle(Palette.ink)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
