import SpiccioliCore
import SwiftUI

/// What makes up a category of the month, on two floors: in its colour how much, against the
/// months before; on the sheet its subcategories, then the movements, each with how much of it
/// counts here (a 202 € withdrawal counts 2 € of fee).
struct CategorySpendingView: View {
    let model: SummaryModel
    let categoryID: UUID?

    var body: some View {
        let total = model.total(of: categoryID)
        let spent = total?.amount ?? .zero(model.summary.totalExpenses.currency)
        let look = model.look(of: categoryID)
        FloorScreen(
            title: model.name(of: categoryID), floor: .category(look), summary: spent.shown()
        ) {
            upperFloor(spent, vouchers: total?.vouchers, look: look)
        } sheet: {
            let lines = model.lines(of: categoryID)
            VStack(alignment: .leading, spacing: 28) {
                if let children = total?.children, !children.isEmpty { subcategories(children) }
                if !lines.isEmpty {
                    SummaryLinesSection(
                        lines: lines, look: model.look(of:), accountName: model.accountName(of:))
                }
            }
        }
    }

    private func upperFloor(_ spent: Money, vouchers: Money?, look: CategoryLook) -> some View {
        let history = model.history(of: categoryID)
        return VStack(alignment: .leading, spacing: Spacing.small) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: Spacing.small) {
                    Text(model.monthName.prefix(1).uppercased() + model.monthName.dropFirst())
                        .typeFont(.caption).foregroundStyle(.secondary)
                    HeroAmount(money: spent)
                }
                Spacer(minLength: Spacing.small)
                FloorBadge(symbol: look.symbol)
            }
            if let text = Self.comparison(with: history) { Text(text).typeFont(.strong) }
            if let vouchers { VouchersLine(vouchers: vouchers) }
            // One column alone compares nothing: the months start with the first movement.
            if history.months.count > 1 {
                MonthColumns(
                    columns: history.months.map { month in
                        MonthColumn(
                            id: month.month, label: month.month.abbreviatedName,
                            value: month.amount.amount)
                    },
                    ground: .floor
                )
                .padding(.top, Spacing.medium)
            }
        }
    }

    /// "↓ 24 € sotto la media di 299 €", the average of the months before: in euro, as the Home's
    /// comparison, and with no cents.
    private static func comparison(with history: CategoryHistory) -> String? {
        guard let average = history.average, let change = history.changeFromAverage else {
            return nil
        }
        let usual = "la media di \(average.shown(wholeUnits: true))"
        if change.amount == 0 { return "Come \(usual)" }
        return change.isNegative
            ? "↓ \((-change).shown(wholeUnits: true)) sotto \(usual)"
            : "↑ \(change.shown(wholeUnits: true)) sopra \(usual)"
    }

    private func subcategories(_ children: [CategoryTotal]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            Text("Sottocategorie").typeStyle(.section)
            DividedRows {
                ForEach(children) { child in
                    let route = SpendingRoute(part: .category(child.categoryID), from: .parentPage)
                    NavigationLink(value: route) {
                        LegendRow(
                            color: model.look(of: categoryID).color,
                            title: model.name(of: child.categoryID), amount: child.amount)
                    }
                    .buttonStyle(.row)
                    .zoomSource(route)
                }
            }
        }
    }
}

/// The category's symbol on its own colour.
private struct FloorBadge: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 22, weight: .semibold))
            .frame(width: 52, height: 52)
            .background(Palette.onFloor, in: .circle)
            .accessibilityHidden(true)
    }
}

/// The withdrawals behind the "Contanti" line: cash I don't follow counts as spent the day I
/// withdraw it; a deposit back to the bank lowers it.
struct CashSpendingView: View {
    let model: SummaryModel

    var body: some View {
        let cash = model.summary.cash
        let look = model.look(of: .cash)
        FloorScreen(
            title: model.name(of: .cash), floor: .category(look), summary: cash.shown()
        ) {
            VStack(alignment: .leading, spacing: Spacing.small) {
                Text("Prelevato a \(model.monthNameInText)").typeFont(.caption)
                    .foregroundStyle(.secondary)
                HeroAmount(money: cash)
                Text("Non segui i contanti: quello che prelevi conta come speso.")
                    .typeFont(.caption)
            }
        } sheet: {
            if !model.cashLines.isEmpty {
                SummaryLinesSection(
                    title: "Prelievi", lines: model.cashLines, look: { _ in look },
                    accountName: model.accountName(of:))
            }
        }
    }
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
