import SpiccioliCore
import SwiftUI

/// A category I keep on the Home: what it cost this month, its usual, its months. Opens its
/// page. Nothing for a category that is not there (not synced yet).
struct CategoryCard: View {
    let model: SummaryModel
    let categoryID: UUID

    var body: some View {
        if model.hasCategory(categoryID) {
            let route = SpendingRoute(part: .category(categoryID), from: .pinned)
            NavigationLink(value: route) { card }
                .buttonStyle(.row)
                .zoomSource(route)
        }
    }

    private var card: some View {
        let history = model.history(of: categoryID)
        let spent = history.months.last?.amount ?? model.summary.totalExpenses
        return VStack(alignment: .leading, spacing: Spacing.medium) {
            HStack(spacing: Spacing.medium) {
                CategoryBadge(look: model.look(of: categoryID))
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.name(of: categoryID)).typeStyle(.strong)
                    Text(
                        history.average.map { "di solito \($0.shown(wholeUnits: true))" }
                            ?? model.monthName
                    )
                    .typeStyle(.caption)
                }
                Spacer(minLength: Spacing.small)
                MoneyText(money: spent)
                    .font(AppFont.text(17, weight: .bold, relativeTo: .headline))
                Chevron()
            }
            if history.months.count > 1 {
                MonthColumns(
                    columns: history.months.map {
                        MonthColumn(
                            id: $0.month, label: $0.month.abbreviatedName, value: $0.amount.amount)
                    },
                    height: 64)
            }
        }
        .foregroundStyle(Palette.ink)
        .padding(.vertical, Spacing.small)
    }
}
