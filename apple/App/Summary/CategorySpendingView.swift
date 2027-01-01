import SpiccioliCore
import SwiftUI

/// What makes up a line of the summary: how much this month against the months before, its
/// subcategories, then the movements, each with how much of it counts here (a 202 € withdrawal
/// counts 2 € of fee).
struct CategorySpendingView: View {
    let model: SummaryModel
    let categories: CategoriesModel
    let categoryID: UUID?

    var body: some View {
        let total = model.total(of: categoryID)
        let lines = model.lines(of: categoryID)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                hero(total, history: model.history(of: categoryID))
                if let children = total?.children, !children.isEmpty {
                    Text("Sottocategorie").typeStyle(.section).padding(.top, Spacing.small)
                    subcategories(children)
                }
                if !lines.isEmpty {
                    SummaryLinesSection(
                        lines: lines, look: model.look(of:), accountName: model.accountName(of:))
                }
            }
            .buttonStyle(.plain)  // links keep the rows' colours, not the tint
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.small)
        }
        .background(Palette.background)
        .screenTitle("Categoria")
    }

    /// The badge big, the name, the month.
    private var header: some View {
        HStack(spacing: 14) {
            CategoryBadge(look: model.look(of: categoryID), size: .large)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.name(of: categoryID))
                    .font(AppFont.display(30, relativeTo: .largeTitle))
                    .tracking(-0.9)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2).minimumScaleFactor(0.7)
                Text(model.monthName.prefix(1).uppercased() + model.monthName.dropFirst())
                    .typeStyle(.caption)
            }
        }
    }

    /// How much this month, against the average of the months before, and the months as
    /// columns.
    private func hero(_ total: CategoryTotal?, history: CategoryHistory) -> some View {
        let spent = total?.amount ?? .zero(model.summary.totalExpenses.currency)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom, spacing: Spacing.small) {
                VStack(alignment: .leading, spacing: 6) {
                    HeroAmount(money: spent, size: 40)
                    if let note = total?.vouchers.shortVouchersNote {
                        Text(note).typeStyle(.caption)
                    }
                    if let average = history.average {
                        Text("media dei mesi prima: \(Self.whole(average))")
                            .typeStyle(.caption)
                    }
                }
                Spacer(minLength: 0)
                if let change = history.changeFromAverage, change.amount != 0 {
                    comparison(change)
                }
            }
            // One column alone compares nothing: the months start with the first movement.
            if history.months.count > 1 {
                MonthColumns(
                    columns: history.months.map { month in
                        MonthColumn(
                            id: month.month, label: month.month.abbreviatedName,
                            value: month.amount.amount)
                    }
                )
                .padding(.top, Spacing.regular)
            }
        }
        .card()
        .overlay(alignment: .topTrailing) {
            Doodle.sparkle(size: 22).padding(.top, 14).padding(.trailing, 16)
        }
    }

    /// "↓ 24 € sotto la media" in lime (spending less is good news), "↑ 40 € sopra la media"
    /// neutral: never red. In euro, as the Home's comparison.
    private func comparison(_ change: Money) -> some View {
        let less = change.isNegative
        let amount = Self.whole(less ? -change : change)
        return Pill(
            title: less ? "↓ \(amount) sotto la media" : "↑ \(amount) sopra la media",
            tone: less ? .positive : .neutral)
    }

    /// "238 €": an average needs no cents.
    private static func whole(_ money: Money) -> String {
        money.shown(wholeUnits: true)
    }

    private func subcategories(_ children: [CategoryTotal]) -> some View {
        DividedRows {
            ForEach(children) { child in
                NavigationLink(value: SummaryCategory(categoryID: child.categoryID)) {
                    LegendRow(
                        color: model.look(of: categoryID).color,
                        title: model.name(of: child.categoryID), amount: child.amount
                    )
                    .contentShape(.rect)
                }
            }
        }
        .padding(.horizontal, Spacing.regular)
        .padding(.vertical, Spacing.tight)
        .card(padding: 0)
    }
}

/// The withdrawals behind the "Contanti" line: cash I don't follow counts as spent the day I
/// withdraw it; a deposit back to the bank lowers it.
struct CashSpendingView: View {
    let model: SummaryModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Prelevato a \(model.month.shortName)").typeStyle(.label)
                    HeroAmount(money: model.summary.cash, size: 40)
                    Text("Non segui i contanti: quello che prelevi conta come speso.")
                        .typeStyle(.caption)
                        .padding(.top, 4)
                }
                .card()
                if !model.cashLines.isEmpty {
                    SummaryLinesSection(
                        title: "Prelievi", lines: model.cashLines, look: { _ in Self.look },
                        accountName: model.accountName(of:))
                }
            }
            .buttonStyle(.plain)  // links keep the rows' colours, not the tint
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.small)
        }
        .background(Palette.background)
        .screenTitle("Contanti")
    }

    /// Butter and a banknote, as the "Contanti" line on the Home.
    private static let look = CategoryLook(.butter, "banknote")
}

extension CalendarMonth {
    /// "nov".
    var abbreviatedName: String {
        firstDay.startOfDay().formatted(.dateTime.month(.abbreviated))
    }
}

/// A movement behind a line of the summary or of an event, as a movement row: its badge, the
/// title, then what counts of it. The amount is what counts, signed as money that moved (spending
/// "−25,00 €", a refund that lowers it "+30,00 €" in lime), like the Movimenti list.
struct SummaryLineRow: View {
    let line: SummaryLine
    let look: CategoryLook
    /// What comes first in the notes: "3 ott · Fineco" in an event; nil where the day is a header.
    var context: String?

    private var movement: Movement { line.block.movement }

    /// "su 100,00 €" when only my share counts (a dinner for four), else "su 202,00 €" when
    /// only part of the movement counts here (the fee of a withdrawal); "mese 3 di 12 · su
    /// 145,37 €" when it counts on several months.
    private var whole: String? {
        let paid =
            line.paid != line.amount ? line.paid.amount : -movement.baseAmount.amount
        let month = line.accrual.map { "mese \($0.number) di \($0.of)" }
        guard paid != line.amount.amount else { return month }
        let of = "su " + paid.shown(in: line.amount.currency)
        return month.map { $0 + " · " + of } ?? of
    }

    private var notes: String {
        [context, whole, line.isProvisional ? "provvisorio" : nil]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    var body: some View {
        MovementRowContent(
            look: look, title: movement.displayTitle, notes: notes, amount: -line.amount)
    }
}

extension Money {
    static func zero(_ currency: String) -> Money {
        try! Money(0, currency: currency)
    }
}
