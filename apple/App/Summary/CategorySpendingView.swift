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
                        NavigationLink(value: line.block.id) { SummaryLineRow(line: line) }
                    }
                }
            }
        }
        .navigationTitle(model.name(of: categoryID))
    }
}

struct SummaryLineRow: View {
    let line: SummaryLine

    private var movement: Movement { line.block.movement }

    /// "su 100,00 €" when only my share counts (a dinner for four), else "su 202,00 €" when
    /// only part of the movement counts here (the fee of a withdrawal).
    private var whole: String? {
        let paid =
            line.paid != line.amount ? line.paid.amount : -movement.baseAmount.amount
        guard paid != line.amount.amount else { return nil }
        return "su " + paid.formatted(.currency(code: line.amount.currency))
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(movement.displayTitle).lineLimit(1)
                if let whole {
                    Text(whole).font(.caption).foregroundStyle(.secondary)
                }
                if line.isProvisional {
                    Text("Provvisorio: non so ancora quanto torna")
                        .font(.caption).foregroundStyle(.orange)
                }
            }
            Spacer()
            MoneyText(money: line.amount)
        }
    }
}

extension Money {
    static func zero(_ currency: String) -> Money {
        try! Money(0, currency: currency)
    }
}
