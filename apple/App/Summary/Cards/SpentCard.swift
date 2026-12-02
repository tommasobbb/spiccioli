import SpiccioliCore
import SwiftUI

/// The answer to the Home's question: how much I spent this month, what came in, what is left.
struct SpentCard: View {
    let model: SummaryModel

    var body: some View {
        let summary = model.summary
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text("Speso a \(model.month.shortName)")
                    .font(AppFont.text(13, weight: .bold, relativeTo: .subheadline))
                    .opacity(0.85)
                HideAmountsButton().padding(.vertical, -14)  // tappable, without a taller line
            }
            HeroAmount(money: summary.totalExpenses)
                .padding(.top, 6).padding(.bottom, 10)
            HStack(spacing: 6) {
                if let change = model.changeFromPreviousMonth, change.amount != 0 {
                    comparison(change)
                }
                if summary.isProvisional { Pill(title: "Provvisorio", tone: .plain) }
            }
            HStack(spacing: 10) {
                heroBox("Entrate", summary.totalIncome)
                if summary.net.isNegative {
                    heroBox("Hai speso in più", -summary.net)
                } else {
                    heroBox("Ti restano", summary.net)
                }
            }
            .padding(.top, 14)
        }
        .card(.accent, padding: 20)
        .overlay(alignment: .topTrailing) {
            Doodle.sparkle(size: 30).padding(.top, 14).padding(.trailing, 18)
        }
        .overlay(alignment: .bottomTrailing) {
            // Runs off the edge: the card's corner cuts it.
            Doodle.squiggle(width: 80, color: Palette.onAccent.opacity(0.5))
                .offset(x: 22, y: -2)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .clipShape(.rect(cornerRadius: Radius.card))
        }
    }

    /// "↓ 212,40 € meno di ottobre" in lime (spending less is good news); "↑ 40,00 € più di
    /// ottobre" in white: never red. While the month goes on, "meno che al 5 ottobre".
    private func comparison(_ change: Money) -> some View {
        let less = change.isNegative
        let amount = (less ? -change : change).shown()
        let sign = less ? "↓ \(amount) meno" : "↑ \(amount) più"
        let than =
            model.comparedDay.map { "che al \($0.day) \(model.previousMonthName)" }
            ?? "di \(model.previousMonthName)"
        return Pill(title: "\(sign) \(than)", tone: less ? .positive : .plain)
    }

    private func heroBox(_ title: String, _ money: Money) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(AppFont.text(12, weight: .semibold, relativeTo: .caption))
                .opacity(0.8)
            MoneyText(money: money)
                .font(AppFont.text(17, weight: .bold, relativeTo: .headline))
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Spacing.medium)
        .padding(.vertical, 10)
        .background(Palette.onAccent.opacity(0.14), in: .rect(cornerRadius: 12))
    }
}
