import SpiccioliCore
import SwiftUI

/// A movement typed by hand, as it is being edited: the amount stays text until saved.
struct TypedDraft: Identifiable, Equatable {
    /// The movement being edited, nil for a new one.
    var editing: UUID?
    var accountID: UUID?
    var day = Date()
    var isOutflow = true
    var amount = ""
    var counterparty = ""
    var kind: SplitKind? = .expense
    var categoryID: UUID?
    /// More than one: what it is gets changed with the split editor, not here.
    var pieces = 1

    var id: UUID { editing ?? Self.newID }
    private static let newID = UUID()

    init(accountID: UUID?) { self.accountID = accountID }

    /// A new expense on the cash I follow, else on the first manual account. Cash I don't follow
    /// is no default: what I type there does not count.
    static func newExpense(accounts: [Account]) -> TypedDraft {
        let typable = accounts.filter { $0.isManual && !$0.isUntrackedCash }
        return TypedDraft(accountID: typable.first { $0.key == "cash" }?.id ?? typable.first?.id)
    }

    init(_ block: MovementBlock) {
        editing = block.id
        accountID = block.movement.accountID
        day = block.movement.date.startOfDay()
        isOutflow = block.movement.amount.isNegative
        amount = abs(block.movement.amount.amount).formatted(.number.grouping(.never))
        counterparty = block.movement.counterparty ?? ""
        pieces = block.splits.count
        if block.splits.count == 1 {
            kind = block.splits[0].kind
            categoryID = block.splits[0].categoryID
        }
    }
}

/// Type a movement: cash, or a card payment before the bank says so (it merges with the bank's
/// row when that arrives).
struct TypedMovementView: View {
    let model: MovementsModel
    let accounts: AccountsModel
    let categories: CategoriesModel
    @State var draft: TypedDraft
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            if let message = model.message {
                Text(message).font(.footnote).foregroundStyle(.orange)
            }
            Section {
                Picker("Segno", selection: $draft.isOutflow) {
                    Text("Uscita").tag(true)
                    Text("Entrata").tag(false)
                }
                .pickerStyle(.segmented)
                TextField("Importo (es. 2,50)", text: $draft.amount)
                    #if os(iOS)
                        .keyboardType(.decimalPad)
                    #endif
                TextField("Dove / chi", text: $draft.counterparty)
                DatePicker("Data", selection: $draft.day, displayedComponents: .date)
                Picker("Conto", selection: $draft.accountID) {
                    ForEach(accounts.active) { account in
                        Text(account.displayName).tag(UUID?.some(account.id))
                    }
                }
            }
            if draft.pieces > 1 {
                Section("Cos'è") {
                    Text("Diviso in \(draft.pieces) parti: si cambiano dal movimento.")
                        .foregroundStyle(.secondary)
                }
            } else {
                whatItIs
            }
            if draft.editing != nil {
                Section {
                    Button("Elimina movimento", role: .destructive) {
                        if let id = draft.editing, model.deleteTyped(id) { dismiss() }
                    }
                }
            }
        }
        .navigationTitle(draft.editing == nil ? "Nuovo movimento" : "Modifica")
        .onChange(of: draft.kind) { _, kind in
            if categories.category(id: draft.categoryID)?.kind != kind?.categoryKind {
                draft.categoryID = nil
            }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Salva") {
                    if model.saveTyped(
                        draft, account: accounts.account(id: draft.accountID),
                        category: categories.category(id: draft.categoryID),
                        baseCurrency: accounts.baseCurrency)
                    {
                        dismiss()
                    }
                }
            }
        }
    }

    /// An expense on cash I don't follow would count the withdrawal twice: the summary skips it.
    private var isSkippedBySummary: Bool {
        (draft.kind == .expense || draft.kind == nil)
            && accounts.account(id: draft.accountID)?.isUntrackedCash == true
    }

    private var whatItIs: some View {
        Section {
            Picker("Natura", selection: $draft.kind) {
                ForEach(SplitKind?.choices, id: \.self) { Text($0.label).tag($0) }
            }
            if let categoryKind = draft.kind?.categoryKind {
                NavigationLink {
                    CategoryPicker(
                        categories: categories, kind: categoryKind, selected: draft.categoryID
                    ) { draft.categoryID = $0?.id }
                } label: {
                    LabeledContent(
                        "Categoria",
                        value: categories.category(id: draft.categoryID)?.displayName ?? "Nessuna")
                }
            }
        } header: {
            Text("Cos'è")
        } footer: {
            if isSkippedBySummary {
                Label(
                    "Non segui i contanti: questa spesa non conta nel Riepilogo, "
                        + "perché il prelievo conta già come speso.",
                    systemImage: "exclamationmark.triangle"
                )
                .foregroundStyle(.orange)
            }
        }
    }
}
