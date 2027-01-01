import SpiccioliCore
import SwiftUI

/// The Home's upper floor: how much I spent this month, and how it is going against the month
/// before. The title in the bar already names the month.
struct MonthFloor: View {
    let model: SummaryModel

    var body: some View {
        let summary = model.summary
        VStack(alignment: .leading, spacing: Spacing.small) {
            Text(caption).typeFont(.caption).foregroundStyle(.secondary)
            HeroAmount(money: summary.totalExpenses)
            FlowLayout(spacing: 6) {
                if let change = model.changeFromPreviousMonth, change.amount != 0 {
                    comparison(change)
                }
                if summary.isProvisional { Pill(title: "Provvisorio", tone: .plain) }
            }
            VouchersLine(vouchers: summary.voucherExpenses)
        }
    }

    /// "Speso finora · giorno 22 di 31", or "Speso a ottobre" for a month that is over.
    private var caption: String {
        guard model.isCurrentMonth else { return "Speso a \(model.monthNameInText)" }
        let count = model.days.days.count
        return "Speso finora · giorno \(min(CalendarDay(Date()).day, count)) di \(count)"
    }

    /// "↓ 212,40 € meno che al 5 novembre" in lime (spending less is good news); "↑ 40,00 € più
    /// che al 5 novembre" in white: never red.
    private func comparison(_ change: Money) -> some View {
        let less = change.isNegative
        let amount = (less ? -change : change).shown()
        let sign = less ? "↓ \(amount) meno" : "↑ \(amount) più"
        let than =
            model.comparedDay.map { "che al \($0.day) \(model.previousMonthName)" }
            ?? "di \(model.previousMonthName)"
        return Pill(title: "\(sign) \(than)", tone: less ? .positive : .plain)
    }
}

/// "di cui 45,20 € in buoni pasto" on an upper floor; nothing when there are none.
struct VouchersLine: View {
    let vouchers: Money

    var body: some View {
        if let note = vouchers.vouchersNote {
            HStack(spacing: 6) {
                Image(systemName: "ticket").imageScale(.small).accessibilityHidden(true)
                Text(note)
            }
            .typeFont(.caption)
            .foregroundStyle(.secondary)
        }
    }
}

/// On top of the Home's sheet: what came in this month, and what is left of it.
struct MonthFigures: View {
    let summary: SpendingSummary

    var body: some View {
        let net = summary.net
        // What is left counts real money only: said when there are vouchers, or the numbers would
        // not seem to add up.
        let netNote = summary.hasVouchers ? "senza buoni pasto" : nil
        HStack(alignment: .top, spacing: Spacing.regular) {
            figure(
                "Entrate", summary.totalIncome, signed: summary.totalIncome.amount != 0,
                note: summary.voucherIncome.shortVouchersNote)
            if net.isNegative {
                figure("Hai speso in più", -net, note: netNote)
            } else {
                figure("Ti restano", net, note: netNote)
            }
        }
    }

    private func figure(_ title: String, _ money: Money, signed: Bool = false, note: String?)
        -> some View
    {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).typeStyle(.caption)
            Text(money.shown(signed: signed))
                .font(AppFont.display(20, relativeTo: .headline).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.7)
                .accessibilityLabel(
                    AmountPrivacy.shared.isHidden ? AmountPrivacy.spokenMask : money.shown())
            if let note { Text(note).typeStyle(.caption).lineLimit(1).minimumScaleFactor(0.7) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
