import SpiccioliCore
import SwiftUI

/// The sheet behind a movement's category chip, in the Inbox and in the weekly ritual. Picking a
/// category also says what the movement is and makes it seen; "Ricordalo" can make a rule of it.
struct InboxCategorySheet: View {
    let block: MovementBlock
    let model: MovementsModel
    let categories: CategoriesModel
    let rules: RulesModel
    let close: () -> Void

    var body: some View {
        NavigationStack {
            picker
                .toolbar {
                    // The Mac cannot swipe a sheet away.
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Annulla", action: close)
                    }
                }
        }
    }

    private var picker: some View {
        let split = block.splits.first
        let kind = split?.kind ?? (block.movement.amount.isNegative ? .expense : .income)
        return CategoryPicker(
            categories: categories, kind: Self.categoryKind(of: block) ?? .expense,
            selected: split?.categoryID, title: "Che cos'è?", subtitle: subtitle,
            remember: .rule(for: block, as: kind, in: rules)
        ) { category, remember in
            model.classify(
                block.id, as: kind, category: category, andSee: true, remember: remember)
        }
    }

    /// "Amazon · -56,00 € · mer 26 nov": the picker says what it is classifying.
    private var subtitle: String {
        let movement = block.movement
        return [
            movement.displayTitle,
            movement.amount.amount.formatted(.currency(code: movement.amount.currency)),
            movement.date.startOfDay().formatted(.dateTime.weekday().day().month(.abbreviated)),
        ].joined(separator: " · ")
    }

    /// Which categories fit the movement: those of its kind, or (not classified yet) spending
    /// for money out and income for money in. Nil when no category can fit: a transfer, or
    /// several splits (the split editor says those), and then the row shows no chip.
    static func categoryKind(of block: MovementBlock) -> CategoryKind? {
        guard block.splits.count == 1, let split = block.splits.first else { return nil }
        guard let kind = split.kind else {
            return block.movement.amount.isNegative ? .expense : .income
        }
        return kind.categoryKind
    }
}
