import SpiccioliCore
import SwiftUI

/// One movement: its facts from the bank, and what the user can change on it (title, what it
/// is, seen).
struct MovementDetailView: View {
    let model: MovementsModel
    let categories: CategoriesModel
    let rules: RulesModel
    let accounts: AccountsModel
    let id: UUID
    @State private var title = ""
    @State private var newRule: RuleDraft?
    @State private var editing: TypedDraft?

    var body: some View {
        if let block = model.block(id: id) {
            details(of: block)
        } else {
            ContentUnavailableView("Movimento non più disponibile", systemImage: "tray")
        }
    }

    @ViewBuilder
    private func details(of block: MovementBlock) -> some View {
        let movement = block.movement
        Form {
            if let message = model.message {
                Text(message).font(.footnote).foregroundStyle(.orange)
            }
            Section {
                LabeledContent("Importo") {
                    Text(movement.amount.amount, format: .currency(code: movement.amount.currency))
                        .monospacedDigit()
                }
                LabeledContent(
                    "Data", value: movement.date.startOfDay().formatted(date: .long, time: .omitted)
                )
                if let counterparty = movement.counterparty {
                    LabeledContent("Controparte", value: counterparty)
                }
                LabeledContent("Descrizione", value: movement.description)
                LabeledContent(
                    "Stato", value: movement.status == .pending ? "In attesa" : "Contabilizzato")
                if let account = accounts.account(id: movement.accountID) {
                    LabeledContent("Conto", value: account.displayName)
                }
                if movement.origin == .manual {
                    LabeledContent(
                        "Origine",
                        value: movement.sourceRecordID == nil
                            ? "Segnato a mano" : "Segnato a mano, poi arrivato dalla banca")
                }
                if block.isEditableByHand {
                    Button("Modifica importo, data, conto") { editing = TypedDraft(block) }
                }
            }
            Section("Titolo") {
                TextField(movement.counterparty ?? movement.description, text: $title)
                    .onSubmit { model.setTitle(title, for: id) }
            }
            classification(of: block)
            Section {
                Button("Crea regola da questo movimento", systemImage: "wand.and.stars") {
                    newRule = rules.draft(from: block)
                }
            }
            Section {
                if movement.review == .seen {
                    Label("Visto", systemImage: "checkmark.circle")
                } else {
                    Button("Segna come visto") { model.markSeen(id) }
                }
            }
        }
        .navigationTitle(movement.displayTitle)
        .onAppear { title = movement.title ?? "" }
        .sheet(item: $editing) { draft in
            NavigationStack {
                TypedMovementView(
                    model: model, accounts: accounts, categories: categories, draft: draft)
            }
        }
        .sheet(item: $newRule) { draft in
            NavigationStack {
                RuleEditorView(model: rules, categories: categories, draft: draft)
                    .task { await rules.observe() }
            }
        }
        .onDisappear { model.setTitle(title, for: id) }  // going back also saves the title
    }

    @ViewBuilder
    private func classification(of block: MovementBlock) -> some View {
        Section("Classificazione") {
            if let split = block.splits.first, block.splits.count == 1 {
                let category = categories.category(id: split.categoryID)
                Picker(
                    "Natura",
                    selection: Binding(
                        get: { split.kind },
                        set: { model.classify(id, as: $0, category: category) })
                ) {
                    ForEach(SplitKind?.choices, id: \.self) { Text($0.label).tag($0) }
                }
                if let categoryKind = split.kind?.categoryKind {
                    NavigationLink {
                        CategoryPicker(
                            categories: categories, kind: categoryKind, selected: split.categoryID
                        ) { model.classify(id, as: split.kind, category: $0) }
                    } label: {
                        LabeledContent("Categoria", value: category?.displayName ?? "Nessuna")
                    }
                }
            } else {
                // The split editor comes with advances: until then, read only.
                ForEach(block.splits) { split in
                    LabeledContent(
                        [split.kind.label, categories.category(id: split.categoryID)?.displayName]
                            .compactMap { $0 }.joined(separator: " · ")
                    ) {
                        Text(split.amount.amount, format: .currency(code: split.amount.currency))
                            .monospacedDigit()
                    }
                }
            }
        }
    }
}
