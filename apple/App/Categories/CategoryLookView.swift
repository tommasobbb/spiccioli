import SpiccioliCore
import SwiftUI

/// Choose a category's pastel and symbol. Every tap saves (and syncs), like the other edits of a
/// category; "Automatico" gives a field back to the default: the category's own, or its group's.
struct CategoryLookView: View {
    let model: CategoriesModel
    let id: UUID

    private static let colorGrid = Array(
        repeating: GridItem(.flexible(), spacing: Spacing.small), count: 7)
    private static let symbolGrid = Array(
        repeating: GridItem(.flexible(), spacing: 10), count: 6)

    var body: some View {
        if let category = model.category(id: id) {
            content(category, look: model.look(of: id) ?? .unclassified)
        } else {
            ContentUnavailableView("Categoria non più disponibile", systemImage: "folder")
        }
    }

    private func content(_ category: Category, look: CategoryLook) -> some View {
        ScrollView {
            VStack(spacing: Spacing.regular) {
                VStack(spacing: Spacing.small) {
                    CategoryBadge(look: look, size: .large)
                    Text(category.displayName).typeStyle(.strong)
                }
                .padding(.vertical, Spacing.small)
                colors(category)
                ForEach(CategorySymbols.groups) { group in
                    symbols(group, category: category, look: look)
                }
                Text(
                    category.parentID == nil
                        ? "Automatico: l'aspetto che la categoria ha di suo."
                        : "Automatico: il colore della sua categoria, e il simbolo che ha di suo."
                )
                .typeStyle(.caption).foregroundStyle(Palette.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.small)
        }
        .background(Palette.background)
        .screenTitle("Icona e colore")
    }

    private func colors(_ category: Category) -> some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            header("Colore", isAutomatic: category.color == nil) {
                model.setLook(id, symbol: category.symbol, color: nil)
            }
            LazyVGrid(columns: Self.colorGrid, spacing: Spacing.small) {
                ForEach(CategoryPastel.allCases, id: \.self) { pastel in
                    let isChosen = category.color == pastel.name
                    Button {
                        model.setLook(id, symbol: category.symbol, color: pastel.name)
                    } label: {
                        Circle()
                            .fill(pastel.badge)
                            .frame(width: 32, height: 32)
                            .padding(4)
                            .overlay {
                                if isChosen { Circle().strokeBorder(Palette.ink, lineWidth: 2) }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(pastel.spokenName)
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
        }
        .card()
    }

    /// Each symbol on the colour the category has now, so the grid is a preview.
    private func symbols(
        _ group: CategorySymbols.Group, category: Category, look: CategoryLook
    ) -> some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            if group.id == CategorySymbols.groups.first?.id {
                header("Simbolo", isAutomatic: category.symbol == nil) {
                    model.setLook(id, symbol: nil, color: category.color)
                }
            }
            Text(group.title).typeStyle(.label).foregroundStyle(Palette.muted)
            LazyVGrid(columns: Self.symbolGrid, spacing: 10) {
                ForEach(group.symbols, id: \.self) { symbol in
                    let isChosen = category.symbol == symbol
                    Button {
                        model.setLook(id, symbol: symbol, color: category.color)
                    } label: {
                        CategoryBadge(
                            look: CategoryLook(
                                tint: look.badge, symbol: symbol, symbolColor: look.symbolColor)
                        )
                        .padding(3)
                        .overlay {
                            if isChosen {
                                RoundedRectangle(cornerRadius: Radius.badge + 3)
                                    .strokeBorder(Palette.ink, lineWidth: 2)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(symbol)
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    /// The card's title and the "Automatico" chip, selected while nothing is chosen.
    private func header(
        _ title: String, isAutomatic: Bool, reset: @escaping () -> Void
    ) -> some View {
        HStack {
            Text(title).typeStyle(.strong)
            Spacer(minLength: 0)
            Button(action: reset) {
                Chip(
                    title: "Automatico", systemImage: isAutomatic ? "checkmark" : nil,
                    style: isAutomatic ? .selected : .normal)
            }
            .buttonStyle(.plain)
            .disabled(isAutomatic)
        }
    }
}
