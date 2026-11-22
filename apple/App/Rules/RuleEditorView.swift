import SpiccioliCore
import SwiftUI

/// One rule: when it applies, what the movement becomes, and whether it is sure.
struct RuleEditorView: View {
    let model: RulesModel
    let categories: CategoriesModel
    @State var draft: RuleDraft
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            if let message = model.message {
                Text(message).font(.footnote).foregroundStyle(.orange)
            }
            Section {
                TextField("Testo (es. Esselunga)", text: $draft.text)
                Picker("Conto", selection: $draft.accountID) {
                    Text("Qualsiasi conto").tag(UUID?.none)
                    ForEach(model.accounts) { account in
                        Text(account.displayName).tag(UUID?.some(account.id))
                    }
                }
                Picker("Segno", selection: $draft.direction) {
                    ForEach(RuleDirection.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                HStack {
                    TextField("Da € (facoltativo)", text: $draft.amountMin)
                    TextField("A € (facoltativo)", text: $draft.amountMax)
                }
                #if os(iOS)
                    .keyboardType(.decimalPad)
                #endif
            } header: {
                Text("Quando")
            } footer: {
                Text(
                    "Il testo si cerca nella controparte e nella descrizione, senza badare a "
                        + "maiuscole e accenti. Gli importi valgono con qualsiasi segno.")
            }
            Section("Allora") {
                Picker("Natura", selection: $draft.kind) {
                    ForEach(SplitKind.allCases, id: \.self) { kind in
                        Text(SplitKind?.some(kind).label).tag(kind)
                    }
                }
                if draft.kind == .transfer {
                    Picker(
                        draft.direction == .inflow ? "Dal conto" : "Verso il conto",
                        selection: $draft.transferAccountID
                    ) {
                        Text("Da dire").tag(UUID?.none)
                        ForEach(model.accounts.filter { $0.id != draft.accountID }) { account in
                            Text(account.displayName).tag(UUID?.some(account.id))
                        }
                    }
                }
                if let categoryKind = draft.kind.categoryKind {
                    NavigationLink {
                        CategoryPicker(
                            categories: categories, kind: categoryKind, selected: draft.categoryID
                        ) { draft.categoryID = $0?.id }
                    } label: {
                        LabeledContent(
                            "Categoria",
                            value: categories.category(id: draft.categoryID)?.displayName
                                ?? "Nessuna")
                    }
                }
            }
            Section {
                Toggle("Sicura", isOn: $draft.sure)
            } footer: {
                Text(
                    "Una regola sicura segna anche il movimento come visto: non ti chiede di "
                        + "guardarlo.")
            }
            if let count = model.matchCount(of: draft) {
                Section {
                    Text(
                        count == 1
                            ? "Corrisponde a 1 movimento sul telefono."
                            : "Corrisponde a \(count) movimenti sul telefono.")
                }
            }
        }
        .navigationTitle(model.rules.contains { $0.id == draft.id } ? "Regola" : "Nuova regola")
        .onChange(of: draft.kind) { _, kind in
            // A category that does not fit the new kind goes away.
            if categories.category(id: draft.categoryID)?.kind != kind.categoryKind {
                draft.categoryID = nil
            }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Annulla") {
                    model.message = nil
                    dismiss()
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Salva") { if model.save(draft) { dismiss() } }
            }
        }
    }
}
