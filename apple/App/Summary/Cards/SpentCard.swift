import SpiccioliCore
import SwiftUI

/// The answer to the Home's question: how much I spent this month, what came in, what is left.
/// A white card with the spicciolo peeking over its corner: the colour comes from the categories
/// below, not from the card.
struct SpentCard: View {
    let model: SummaryModel

    var body: some View {
        let summary = model.summary
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text("Speso a \(model.month.shortName)")
                    .font(AppFont.text(13, weight: .bold, relativeTo: .subheadline))
                    .foregroundStyle(Palette.muted)
                HideAmountsButton().padding(.vertical, -14)  // tappable, without a taller line
            }
            HeroAmount(money: summary.totalExpenses)
                .padding(.top, 6).padding(.bottom, 10)
            HStack(spacing: 6) {
                if let change = model.changeFromPreviousMonth, change.amount != 0 {
                    comparison(change)
                }
                if summary.isProvisional { Pill(title: "Provvisorio", tone: .neutral) }
            }
            HStack(spacing: 10) {
                heroBox("Entrate", summary.totalIncome)
                if summary.net.isNegative {
                    heroBox("Hai speso in più", -summary.net)
                } else {
                    heroBox("Ti restano", summary.net, isGood: summary.net.amount > 0)
                }
            }
            .padding(.top, 14)
        }
        .card(.tinted, padding: 20)
        .overlay(alignment: .topTrailing) {
            // Peeks over the card's top edge, clear of the amount.
            Spicciolo(mood: .happy, size: 62)
                .offset(y: -24)
                .padding(.trailing, Spacing.regular)
                .accessibilityHidden(true)
        }
        .padding(.top, Spacing.medium)  // room for the mascot above the card
        .overlay(alignment: .bottomTrailing) {
            // Runs off the edge: the card's corner cuts it.
            Doodle.squiggle(width: 80, color: Palette.ink.opacity(0.15))
                .offset(x: 22, y: -2)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .clipShape(.rect(cornerRadius: Radius.card))
        }
    }

    /// "↓ 212,40 € meno di ottobre" in lime (spending less is good news); "↑ 40,00 € più di
    /// ottobre" in grey: never red. While the month goes on, "meno che al 5 ottobre".
    private func comparison(_ change: Money) -> some View {
        let less = change.isNegative
        let amount = (less ? -change : change).shown()
        let sign = less ? "↓ \(amount) meno" : "↑ \(amount) più"
        let than =
            model.comparedDay.map { "che al \($0.day) \(model.previousMonthName)" }
            ?? "di \(model.previousMonthName)"
        return Pill(title: "\(sign) \(than)", tone: less ? .positive : .neutral)
    }

    /// A small box under the amount; what is left, when there is some, sits on lime.
    private func heroBox(_ title: String, _ money: Money, isGood: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(AppFont.text(12, weight: .semibold, relativeTo: .caption))
                .foregroundStyle(Palette.muted)
            MoneyText(money: money)
                .font(AppFont.text(17, weight: .bold, relativeTo: .headline))
                .lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(isGood ? Palette.onPositiveTint : Palette.ink)
                .padding(.horizontal, isGood ? 6 : 0)
                .background(isGood ? Palette.positiveTint : .clear, in: .rect(cornerRadius: 7))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Spacing.medium)
        .padding(.vertical, 10)
        .background(Palette.fill, in: .rect(cornerRadius: 12))
    }
}
