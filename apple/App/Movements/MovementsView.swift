import SpiccioliCore
import SwiftUI

struct MovementsView: View {
    @State var model: MovementsModel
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
                if !model.suggestions.isEmpty {
                    // Until the Inbox: what the app is not sure about, on top.
                    Section("Da confermare (\(model.suggestions.count))") {
                        ForEach(model.suggestions) { suggestion in
                            SuggestionRow(suggestion: suggestion, model: model, accounts: accounts)
                        }
                    }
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
                    typing = TypedDraft(
                        accountID: accounts.active.first { $0.key == "cash" }?.id
                            ?? accounts.active.first(where: \.isManual)?.id)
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
        // On the stack, not on the list: the list counts as gone while a detail is open, and
        // SwiftUI cancels a view's tasks when it goes.
        .task { await model.observe() }
        .task { await model.observeSuggestions() }
        .task { await model.syncNow() }
    }
}

private struct MovementRow: View {
    let block: MovementBlock
    let categories: CategoriesModel

    private var movement: Movement { block.movement }

    /// "Ristoranti e bar", "Giroconto", "Ripartito"; nil while not classified.
    private var meaning: String? {
        guard let split = block.splits.first else { return nil }
        if block.splits.count > 1 { return "Ripartito" }
        return categories.category(id: split.categoryID)?.displayName
            ?? split.kind.map { Optional($0).label }
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(movement.displayTitle)
                    .lineLimit(1)
                    .fontWeight(movement.review == .seen ? .regular : .semibold)
                let notes = [meaning, movement.status == .pending ? "In attesa" : nil]
                    .compactMap { $0 }
                if !notes.isEmpty {
                    Text(notes.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(movement.amount.amount, format: .currency(code: movement.amount.currency))
                .monospacedDigit()
                .foregroundStyle(movement.amount.isNegative ? Color.primary : Color.green)
        }
    }
}

extension Movement {
    /// The user's title, else who was paid, else the bank's description.
    var displayTitle: String { title ?? counterparty ?? description }
}
