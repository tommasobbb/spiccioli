import SpiccioliCore
import SwiftUI

/// The Inbox (Da categorizzare): what the app is not sure about, and the movements I have not
/// looked at yet, each with what a rule says it is. One tap confirms; otherwise I change it.
/// Development screen: the logic is in `Inbox` (Core) and `MovementsModel`.
struct InboxView: View {
    let model: MovementsModel
    let categories: CategoriesModel
    let rules: RulesModel
    let accounts: AccountsModel
    /// The movement whose category I am changing.
    @State private var picking: MovementBlock?

    var body: some View {
        NavigationStack {
            List {
                if let message = model.message {
                    Text(message).font(.footnote).foregroundStyle(.orange)
                }
                if !model.suggestions.isEmpty {
                    Section("Da confermare (\(model.suggestions.count))") {
                        ForEach(model.suggestions) { suggestion in
                            SuggestionRow(suggestion: suggestion, model: model, accounts: accounts)
                        }
                    }
                }
                let inbox = model.inbox
                if !inbox.isEmpty {
                    Section("Da vedere (\(inbox.count))") {
                        ForEach(inbox) { block in
                            row(block)
                        }
                    }
                }
            }
            .overlay {
                if model.hasLoaded && model.inboxCount == 0 {
                    ContentUnavailableView(
                        "Tutto visto", systemImage: "checkmark.circle",
                        description: Text("I movimenti nuovi arrivano qui."))
                }
            }
            .navigationTitle("Inbox")
            .navigationDestination(for: UUID.self) { id in
                MovementDetailView(
                    model: model, categories: categories, rules: rules, accounts: accounts, id: id)
            }
            .refreshable { await model.refresh() }
            .sheet(item: $picking) { block in
                NavigationStack {
                    categoryPicker(for: block)
                        .toolbar {
                            // The Mac cannot swipe a sheet away.
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Annulla") { picking = nil }
                            }
                        }
                }
            }
        }
    }

    private func row(_ block: MovementBlock) -> some View {
        HStack {
            Button("Conferma", systemImage: "checkmark.circle") { model.confirm(block.id) }
                .labelStyle(.iconOnly)
                .font(.title2)
                .buttonStyle(.borderless)
            NavigationLink(value: block.id) {
                MovementRow(block: block, categories: categories, inInbox: true)
            }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button("Conferma", systemImage: "checkmark") { model.confirm(block.id) }
                .tint(.green)
        }
        .swipeActions(edge: .trailing) {
            if categoryKind(of: block) != nil {
                Button("Categoria", systemImage: "folder") { picking = block }
                    .tint(.blue)
            }
        }
        .contextMenu {
            Button("Conferma", systemImage: "checkmark") { model.confirm(block.id) }
            if categoryKind(of: block) != nil {
                Button("Cambia categoria", systemImage: "folder") { picking = block }
            }
        }
    }

    /// Picking a category also says what the movement is and makes it seen.
    private func categoryPicker(for block: MovementBlock) -> some View {
        let split = block.splits.first
        let kind = split?.kind ?? (block.movement.amount.isNegative ? .expense : .income)
        return CategoryPicker(
            categories: categories, kind: categoryKind(of: block) ?? .expense,
            selected: split?.categoryID
        ) { category in
            model.classify(block.id, as: kind, category: category, andSee: true)
        }
    }

    /// Which categories fit the movement: those of its kind, or (not classified yet) spending
    /// for money out and income for money in. Nil when no category can fit: a transfer, or
    /// several splits (the split editor says those).
    private func categoryKind(of block: MovementBlock) -> CategoryKind? {
        guard block.splits.count == 1, let split = block.splits.first else { return nil }
        guard let kind = split.kind else {
            return block.movement.amount.isNegative ? .expense : .income
        }
        return kind.categoryKind
    }
}
