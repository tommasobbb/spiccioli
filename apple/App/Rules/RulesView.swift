import SpiccioliCore
import SwiftUI

/// The rules in the order they are tried: the first one that matches wins.
struct RulesView: View {
    let model: RulesModel
    let categories: CategoriesModel
    @State private var editing: RuleDraft?

    var body: some View {
        List {
            if let message = model.message {
                Text(message).font(.footnote).foregroundStyle(.orange)
            }
            Section {
                ForEach(model.rules) { rule in
                    Button {
                        editing = model.draft(of: rule)
                    } label: {
                        RuleRow(rule: rule, model: model, categories: categories)
                    }
                    .swipeActions {
                        Button("Elimina", systemImage: "trash", role: .destructive) {
                            model.delete(rule)
                        }
                    }
                }
                .onMove { model.reorder(from: $0, to: $1) }
            } footer: {
                Text(
                    "Si prova una regola alla volta, dall'alto: vince la prima che corrisponde. "
                        + "Le regole non toccano i movimenti che hai classificato tu.")
            }
        }
        .overlay {
            if model.rules.isEmpty {
                ContentUnavailableView(
                    "Nessuna regola", systemImage: "wand.and.stars",
                    description: Text("Crea una regola, o parti da un movimento."))
            }
        }
        .navigationTitle("Regole")
        .toolbar {
            #if os(iOS)
                EditButton()
            #endif
            Button("Nuova regola", systemImage: "plus") { editing = model.newDraft() }
        }
        .sheet(item: $editing) { draft in
            NavigationStack {
                RuleEditorView(model: model, categories: categories, draft: draft)
            }
        }
        .task { await model.observe() }
    }
}

private struct RuleRow: View {
    let rule: Rule
    let model: RulesModel
    let categories: CategoriesModel

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(conditions).foregroundStyle(Color.primary)
            Text(outcome).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var conditions: String {
        var parts: [String] = []
        if let text = rule.text { parts.append("«\(text)»") }
        if let account = model.account(id: rule.accountID) { parts.append(account.displayName) }
        if rule.direction != .any { parts.append(rule.direction.label.lowercased()) }
        switch (rule.amountMin, rule.amountMax) {
        case (let low?, let high?): parts.append("da \(low) a \(high)")
        case (let low?, nil): parts.append("da \(low) in su")
        case (nil, let high?): parts.append("fino a \(high)")
        case (nil, nil): break
        }
        return parts.joined(separator: " · ")
    }

    private var outcome: String {
        let kind = SplitKind?.some(rule.kind).label
        let category = categories.category(id: rule.categoryID)?.displayName
        let sure = rule.sure ? "sicura" : nil
        return ["→ " + kind, category, sure].compactMap { $0 }.joined(separator: " · ")
    }
}

extension RuleDraft: Identifiable {}
