import SpiccioliCore
import SwiftUI

/// The rules in the order they are tried: the first one that matches wins. Each reads as a
/// sentence: "se contiene ESSELUNGA › Spesa".
struct RulesView: View {
    let model: RulesModel
    let categories: CategoriesModel
    @State private var editing: RuleDraft?

    var body: some View {
        List {
            if let message = model.message {
                Banner(problem: message).bareRow()
            }
            if model.rules.isEmpty {
                EmptyState(
                    title: "Nessuna regola",
                    text: "Crea una regola, o parti da un movimento."
                ) {
                    Button("Nuova regola") { editing = model.newDraft() }.buttonStyle(.primary)
                }
                .bareRow()
            } else {
                Text(
                    "Le provo dall'alto in basso: vince la prima che corrisponde. "
                        + "Non toccano i movimenti che hai classificato tu."
                )
                .typeStyle(.caption)
                .bareRow()
                Section {
                    ForEach(model.rules) { rule in
                        Button {
                            editing = model.draft(of: rule)
                        } label: {
                            RuleRow(rule: rule, model: model, categories: categories)
                        }
                        .buttonStyle(.plain)
                        .swipeActions {
                            Button("Elimina", systemImage: "trash", role: .destructive) {
                                model.delete(rule)
                            }
                        }
                    }
                    .onMove { model.reorder(from: $0, to: $1) }
                }
                .designRow()
            }
        }
        .designList()
        .screenTitle("Regole", sparkle: true)
        .toolbar {
            #if os(iOS)
                if !model.rules.isEmpty { EditButton() }
            #endif
            Button("Nuova regola", systemImage: "plus") { editing = model.newDraft() }
        }
        .sheet(item: $editing) { draft in
            NavigationStack {
                RuleEditorView(model: model, categories: categories, draft: draft)
            }
        }
        .task { await model.observe() }
        .onDisappear { model.message = nil }  // the model outlives the screen: no stale notes
    }
}

/// One rule as a sentence: the category it gives, "se contiene" and the text, the other
/// conditions, what the movement becomes, and whether it asks first.
private struct RuleRow: View {
    let rule: Rule
    let model: RulesModel
    let categories: CategoriesModel

    var body: some View {
        HStack(spacing: Spacing.medium) {
            CategoryBadge(look: look)
            VStack(alignment: .leading, spacing: 2) {
                Text(rule.text == nil ? "se" : "se contiene").typeStyle(.caption)
                Text(rule.text ?? otherConditions ?? "qualsiasi movimento")
                    .typeStyle(.strong)
                    .lineLimit(2)
                if rule.text != nil, let otherConditions {
                    Text(otherConditions).typeStyle(.caption).lineLimit(1)
                }
                HStack(spacing: 4) {
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold))
                    Text(outcome).lineLimit(1)
                }
                .font(AppFont.text(13, weight: .semibold, relativeTo: .caption))
                .padding(.top, 2)
            }
            Spacer(minLength: Spacing.small)
            Pill(title: rule.sure ? "Sicura" : "Chiede", tone: rule.sure ? .accent : .neutral)
        }
        .foregroundStyle(Palette.ink)
        .padding(.vertical, Spacing.tight)
        .contentShape(.rect)
    }

    private var look: CategoryLook {
        if let look = categories.look(of: rule.categoryID) { return look }
        return rule.kind == .transfer ? .transfer : .unclassified
    }

    /// The account, the direction and the amounts: "Fineco · uscita · fino a 30".
    private var otherConditions: String? {
        var parts: [String] = []
        if let account = model.account(id: rule.accountID) { parts.append(account.displayName) }
        if rule.direction != .any { parts.append(rule.direction.label.lowercased()) }
        // As written in the rule, or dots when amounts are hidden.
        func shown(_ amount: Decimal) -> String {
            AmountPrivacy.shared.isHidden ? AmountPrivacy.mask : "\(amount)"
        }
        switch (rule.amountMin, rule.amountMax) {
        case (let low?, let high?): parts.append("da \(shown(low)) a \(shown(high)) €")
        case (let low?, nil): parts.append("da \(shown(low)) € in su")
        case (nil, let high?): parts.append("fino a \(shown(high)) €")
        case (nil, nil): break
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// "Spesa › Supermercato", or the kind when there is no category ("Giroconto").
    private var outcome: String {
        if let category = categories.category(id: rule.categoryID) {
            let parent = categories.category(id: category.parentID)
            return [parent?.displayName, category.displayName].compactMap { $0 }
                .joined(separator: " › ")
        }
        return SplitKind?.some(rule.kind).label
    }
}

extension RuleDraft: Identifiable {}
