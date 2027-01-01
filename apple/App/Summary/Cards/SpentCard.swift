import SpiccioliCore
import SwiftUI

/// The answer to the Home's question: how much I spent this month and how it is going, then what
/// came in and what is left. A `HeroCard` ("Due piani"): the number on cobalt, the rest on white.
/// The categories are not here: "Dove sono andati" says on what.
/// The spicciolo sits on the seam, and its face follows the comparison with the month before.
struct SpentCard: View {
    let model: SummaryModel

    var body: some View {
        let summary = model.summary
        HeroCard {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    HeroLabel(title)
                    HideAmountsButton(color: Palette.onAccent.opacity(0.78))
                        .padding(.vertical, -14)  // tappable, without a taller line
                    Spacer(minLength: Spacing.small)
                    if let today {
                        HeroLabel("giorno \(today.day) di \(today.of)")
                    }
                }
                if let today {
                    MonthProgress(value: Double(today.day) / Double(today.of))
                        .padding(.top, 2)
                }
                HeroAmount(money: summary.totalExpenses, size: 50)
                    .padding(.top, 10)
                if let note = summary.voucherExpenses.vouchersNote {
                    HeroLabel(note).padding(.top, 2)
                }
                HStack(spacing: 6) {
                    if let change = model.changeFromPreviousMonth, change.amount != 0 {
                        comparison(change)
                    }
                    if summary.isProvisional { Pill(title: "Provvisorio", tone: .plain) }
                }
                .padding(.top, 8)
                .padding(.trailing, 64)  // clear of the spicciolo
            }
        } bottom: {
            HStack(alignment: .top, spacing: 0) {
                floor(
                    "Entrate", summary.totalIncome, note: summary.voucherIncome.shortVouchersNote)
                Rectangle().fill(Palette.hairline).frame(width: 1)
                    .padding(.trailing, Spacing.regular)
                if summary.net.isNegative {
                    floor("Hai speso in più", -summary.net, note: realMoneyNote(summary))
                } else {
                    floor(
                        "Ti restano", summary.net, isGood: summary.net.amount > 0,
                        note: realMoneyNote(summary))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        } seam: {
            Spicciolo(mood: mood, size: 54)
                .offset(y: 27)
                .padding(.trailing, Spacing.regular)
                .accessibilityHidden(true)
        }
    }

    /// The Home's title already names the month: "Speso finora", or "Speso a ottobre" for one
    /// that is over.
    private var title: String {
        model.isCurrentMonth ? "Speso finora" : "Speso a \(model.month.shortName)"
    }

    /// Today, in the month on screen; nil for a month that is over.
    private var today: (day: Int, of: Int)? {
        guard model.isCurrentMonth else { return nil }
        let count = model.days.days.count
        return (min(CalendarDay(Date()).day, count), count)
    }

    /// Happy while I spend less than the month before (or there is nothing to compare),
    /// thoughtful when I spend more.
    private var mood: Spicciolo.Mood {
        guard let change = model.changeFromPreviousMonth, change.amount > 0 else { return .happy }
        return .think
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

    /// What is left counts real money only: said when there are vouchers, or the numbers of the
    /// card would not seem to add up.
    private func realMoneyNote(_ summary: SpendingSummary) -> String? {
        summary.hasVouchers ? "senza buoni pasto" : nil
    }

    /// One half of the white floor; what is left, when there is some, sits on lime.
    private func floor(_ title: String, _ money: Money, isGood: Bool = false, note: String? = nil)
        -> some View
    {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(AppFont.text(12, weight: .semibold, relativeTo: .caption))
                .foregroundStyle(Palette.muted)
            MoneyText(money: money)
                .font(AppFont.display(19, relativeTo: .headline).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(isGood ? Palette.onPositiveTint : Palette.ink)
                .padding(.horizontal, isGood ? 6 : 0)
                .background(isGood ? Palette.positiveTint : .clear, in: .rect(cornerRadius: 7))
            if let note {
                Text(note).typeStyle(.caption).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// How far into the month today is: a thin white line on the cobalt.
private struct MonthProgress: View {
    /// 0 to 1.
    let value: Double

    var body: some View {
        Capsule().fill(Palette.onAccent.opacity(0.22))
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule().fill(Palette.onAccent)
                        .frame(width: proxy.size.width * max(0, min(1, value)))
                }
            }
            .frame(height: 4)
            .accessibilityHidden(true)  // "giorno 18 di 31" says it
    }
}
