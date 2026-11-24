import SpiccioliCore
import SwiftUI

struct MovementsView: View {
    let model: MovementsModel
    let categories: CategoriesModel
    let rules: RulesModel
    let accounts: AccountsModel
    @State private var typing: TypedDraft?

    var body: some View {
        NavigationStack {
            List {
                if let message = model.message {
                    Text(message).font(.footnote).foregroundStyle(.orange)
                }
                ForEach(model.days, id: \.day) { group in
                    Section(group.day.startOfDay().formatted(date: .complete, time: .omitted)) {
                        ForEach(group.blocks) { block in
                            NavigationLink(value: block.id) {
                                MovementRow(block: block, categories: categories)
                            }
                        }
                    }
                }
                if model.pendingEdits > 0 {
                    Text(
                        model.pendingEdits == 1
                            ? "1 modifica da inviare" : "\(model.pendingEdits) modifiche da inviare"
                    )
                    .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .overlay {
                if model.hasLoaded && model.blocks.isEmpty && model.message == nil {
                    ContentUnavailableView(
                        "Nessun movimento", systemImage: "tray",
                        description: Text(
                            "Collega una banca dalla scheda Banche, o segna una spesa con +."))
                }
            }
            .navigationTitle("Movimenti")
            .navigationDestination(for: UUID.self) { id in
                MovementDetailView(
                    model: model, categories: categories, rules: rules, accounts: accounts, id: id)
            }
            .refreshable { await model.refresh() }
            .toolbar {
                // The Mac has no pull to refresh.
                Button("Aggiorna", systemImage: "arrow.clockwise") {
                    Task { await model.refresh() }
                }
                .keyboardShortcut("r")
                Button("Nuovo movimento", systemImage: "plus") {
                    // Cash I don't follow is no default: what I type there does not count.
                    let typable = accounts.active.filter { $0.isManual && !$0.isUntrackedCash }
                    typing = TypedDraft(
                        accountID: typable.first { $0.key == "cash" }?.id ?? typable.first?.id)
                }
                .keyboardShortcut("n")
            }
            .sheet(item: $typing) { draft in
                NavigationStack {
                    TypedMovementView(
                        model: model, accounts: accounts, categories: categories, draft: draft)
                }
            }
        }
    }
}

extension Movement {
    /// The user's title, else who was paid, else the bank's description.
    var displayTitle: String { title ?? counterparty ?? description }
}
