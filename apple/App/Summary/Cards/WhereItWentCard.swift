import SpiccioliCore
import SwiftUI

/// Dove sono andati: the month as one bar split by category, and the largest ones to open.
struct WhereItWentCard: View {
    let model: SummaryModel
    let categories: CategoriesModel
    /// "Tutte": every category, not only the five largest.
    @State private var showingAllCategories = false

    var body: some View {
        let summary = model.summary
        if !summary.expenses.isEmpty || summary.cash.amount != 0 { card(summary) }
    }

    private func card(_ summary: SpendingSummary) -> some View {
        let expenses = summary.expenses
        let shown = showingAllCategories ? expenses : Array(expenses.prefix(Self.categoriesShown))
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Dove sono andati").typeStyle(.section)
                Spacer()
                if expenses.count > Self.categoriesShown {
                    Button(showingAllCategories ? "Meno" : "Tutte") {
                        withAnimation(.snappy) { showingAllCategories.toggle() }
                    }
                    .font(AppFont.text(14, weight: .bold, relativeTo: .subheadline))
                    .foregroundStyle(Palette.ink)
                }
            }
            .padding(.top, 10)
            VStack(spacing: 0) {
                CategoryBar(segments: segments(of: summary))
                    .padding(.bottom, Spacing.small)
                ForEach(shown) { total in
                    Divider().overlay(Palette.hairline)
                    NavigationLink(value: SummaryCategory(categoryID: total.categoryID)) {
                        LegendRow(
                            look: categories.look(of: total.categoryID) ?? .unclassified,
                            title: model.name(of: total.categoryID), amount: total.amount)
                    }
                }
                if summary.cash.amount != 0 {
                    Divider().overlay(Palette.hairline)
                    NavigationLink(value: SummaryCash()) {
                        LegendRow(look: Self.cashLook, title: "Contanti", amount: summary.cash)
                    }
                }
            }
            .card()
        }
    }

    private static let categoriesShown = 5
    /// Cash withdrawn and not followed: butter, as the "Contanti" badge in the mockup.
    private static let cashLook = CategoryLook(.butter, "banknote")
    private static var cashColor: Color { cashLook.color }

    /// One stretch per category (all of them, also those the legend hides), then cash.
    private func segments(of summary: SpendingSummary) -> [CategorySegment] {
        var segments = summary.expenses.map { total in
            CategorySegment(
                id: total.categoryID, color: color(of: total.categoryID),
                value: total.amount.amount)
        }
        if summary.cash.amount > 0 {
            segments.append(
                CategorySegment(id: "cash", color: Self.cashColor, value: summary.cash.amount))
        }
        return segments
    }

    private func color(of categoryID: UUID?) -> Color {
        (categories.look(of: categoryID) ?? .unclassified).color
    }
}
