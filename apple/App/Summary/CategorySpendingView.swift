import SpiccioliCore
import SwiftUI

/// What makes up a line of the summary: its subcategories, then its movements by day, each
/// with how much of it counts here (a 202 € withdrawal counts 2 € of fee).
struct CategorySpendingView: View {
    let model: SummaryModel
    let categories: CategoriesModel
    let categoryID: UUID?

    private var days: [(day: CalendarDay, lines: [SummaryLine])] {
        Dictionary(grouping: model.lines(of: categoryID), by: \.block.movement.date)
            .sorted { $0.key > $1.key }
            .map { (day: $0.key, lines: $0.value) }
    }

    var body: some View {
        let total = model.total(of: categoryID)
        List {
            Section {
                LabeledContent("Speso in \(model.monthName)") {
                    MoneyText(money: total?.amount ?? .zero(model.summary.totalExpenses.currency))
                }
                .fontWeight(.semibold)
            }
            if let children = total?.children, !children.isEmpty {
                Section("Sottocategorie") {
                    ForEach(children) { child in
                        NavigationLink(value: SummaryCategory(categoryID: child.categoryID)) {
                            LabeledContent(model.name(of: child.categoryID)) {
                                MoneyText(money: child.amount)
                            }
                        }
                    }
                }
            }
            ForEach(days, id: \.day) { group in
                Section(group.day.startOfDay().formatted(date: .complete, time: .omitted)) {
                    ForEach(group.lines) { line in
                        NavigationLink(value: line.block.id) {
                            SummaryLineRow(line: line, look: categories.look(of: line.block.splits))
                        }
                    }
                }
            }
        }
        .navigationTitle(model.name(of: categoryID))
    }
}

/// The withdrawals behind the "Contanti" line: cash I don't follow counts as spent the day I
/// withdraw it; a deposit back to the bank lowers it.
struct CashSpendingView: View {
    let model: SummaryModel

    var body: some View {
        List {
            Section {
                LabeledContent("Prelevato in \(model.monthName)") {
                    MoneyText(money: model.summary.cash)
                }
                .fontWeight(.semibold)
            } footer: {
                Text("Non segui i contanti: quello che prelevi conta come speso.")
            }
            Section("Prelievi") {
                ForEach(model.cashLines) { line in
                    NavigationLink(value: line.block.id) {
                        SummaryLineRow(
                            line: line, look: CategoryLook(.butter, "banknote"),
                            context: line.block.movement.date.startOfDay().formatted(
                                date: .abbreviated, time: .omitted))
                    }
                }
            }
        }
        .navigationTitle("Contanti")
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
        let of = "su " + paid.formatted(.currency(code: line.amount.currency))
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
