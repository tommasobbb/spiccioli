import SpiccioliCore
import SwiftUI

/// The top of a screen about one movement (Su più mesi, Anticipo): its badge, its name and
/// "3 gen 2026 · Fineco · −480,00 €".
struct MovementHeader: View {
    let look: CategoryLook
    let title: String
    let subtitle: String

    var body: some View {
        HStack(spacing: Spacing.medium) {
            CategoryBadge(look: look, size: .large)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(AppFont.display(22, relativeTo: .title2))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2)
                Text(subtitle).typeStyle(.caption)
            }
            Spacer(minLength: 0)
        }
    }
}

extension MovementBlock {
    /// "3 gen 2026 · Fineco · −480,00 €"; `amount` is a piece's when the movement has several.
    @MainActor
    func subtitle(amount: Money? = nil, accounts: AccountsModel) -> String {
        let money = amount ?? movement.amount
        return [
            movement.date.startOfDay().formatted(.dateTime.day().month(.abbreviated).year()),
            accounts.account(id: movement.accountID)?.displayName,
            money.amount.formatted(.currency(code: money.currency).sign(strategy: .always())),
        ]
        .compactMap { $0 }.joined(separator: " · ")
    }
}

extension CategoriesModel {
    /// "Spesa › Supermercato": a subcategory with its parent; nil when there is none.
    func path(of categoryID: UUID?) -> String? {
        guard let category = category(id: categoryID) else { return nil }
        guard let parent = self.category(id: category.parentID) else {
            return category.displayName
        }
        return "\(parent.displayName) › \(category.displayName)"
    }
}
