import SpiccioliCore
import SwiftUI

/// A movement to look at: one tap confirms it, otherwise it opens. In the Inbox and in the
/// weekly ritual.
struct InboxRow: View {
    let block: MovementBlock
    let model: MovementsModel
    let categories: CategoriesModel

    var body: some View {
        HStack {
            Button("Conferma", systemImage: "checkmark.circle") { model.confirm(block.id) }
                .labelStyle(.iconOnly)
                .font(.title2)
                .buttonStyle(.borderless)
            NavigationLink(value: block.id) {
                MovementRow(block: block, categories: categories, inInbox: true)
            }
        }
    }
}
