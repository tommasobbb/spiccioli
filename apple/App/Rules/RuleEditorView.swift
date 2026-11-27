import SpiccioliCore
import SwiftUI

/// One rule, read as a sentence in two cards: "Quando" (what the movement looks like) and
/// "Allora" (what it becomes), then how many movements on the phone it matches.
struct RuleEditorView: View {
    let model: RulesModel
    let categories: CategoriesModel
    @State var draft: RuleDraft
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let message = model.message { Text(message).typeStyle(.caption) }
                when
                Text(
                    "Il testo si cerca nella controparte e nella descrizione, senza badare a "
                        + "maiuscole e accenti. Gli importi valgono con qualsiasi segno."
                )
                .typeStyle(.caption)
                .padding(.horizontal, Spacing.tight)
                Image(systemName: "arrow.down")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .frame(maxWidth: .infinity)
                then
                preview
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.small)
        }
        .background(Palette.background)
        .safeAreaInset(edge: .bottom) {
            Button("Salva regola") { if model.save(draft) { dismiss() } }
                .buttonStyle(.primary(.regular, fullWidth: true))
                .keyboardShortcut(.defaultAction)
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.small)
                .background(Palette.background)
        }
        .screenTitle(model.rules.contains { $0.id == draft.id } ? "Regola" : "Nuova regola")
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
        }
    }

    // MARK: Quando

    private var when: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Text("Quando").typeStyle(.label)
            Text("Il testo contiene").typeStyle(.label).padding(.top, Spacing.tight)
            TextField("es. Esselunga", text: $draft.text)
                .font(AppFont.text(16, weight: .semibold))
                .inputField(height: 52)
                .padding(.bottom, Spacing.tight)
            VStack(spacing: 0) {
                KeyValueRow("Conto") {
                    choice(accountName(draft.accountID) ?? "Qualsiasi") {
                        Picker("Conto", selection: $draft.accountID) {
                            Text("Qualsiasi conto").tag(UUID?.none)
                            ForEach(model.accounts) { account in
                                Text(account.displayName).tag(UUID?.some(account.id))
                            }
                        }
                    }
                }
                KeyValueRow("Segno") {
                    choice(draft.direction.label, selected: draft.direction != .any) {
                        Picker("Segno", selection: $draft.direction) {
                            ForEach(RuleDirection.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                    }
                }
                KeyValueRow("Importo") {
                    HStack(spacing: Spacing.small) {
                        amountField("da €", text: $draft.amountMin)
                        amountField("a €", text: $draft.amountMax)
                    }
                }
            }
        }
        .card()
    }

    // MARK: Allora

    private var then: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Allora").typeStyle(.label).padding(.bottom, Spacing.small)
            KeyValueRow("Natura") {
                choice(SplitKind?.some(draft.kind).label) {
                    Picker("Natura", selection: $draft.kind) {
                        ForEach(SplitKind.allCases, id: \.self) { kind in
                            Text(SplitKind?.some(kind).label).tag(kind)
                        }
                    }
                }
            }
            if draft.kind == .transfer {
                KeyValueRow(draft.direction == .inflow ? "Dal conto" : "Verso il conto") {
                    choice(accountName(draft.transferAccountID) ?? "Da dire") {
                        Picker("Conto", selection: $draft.transferAccountID) {
                            Text("Da dire").tag(UUID?.none)
                            ForEach(model.accounts.filter { $0.id != draft.accountID }) {
                                account in
                                Text(account.displayName).tag(UUID?.some(account.id))
                            }
                        }
                    }
                }
            }
            if let categoryKind = draft.kind.categoryKind {
                KeyValueRow("Categoria") {
                    NavigationLink {
                        CategoryPicker(
                            categories: categories, kind: categoryKind, selected: draft.categoryID
                        ) { draft.categoryID = $0?.id }
                    } label: {
                        categoryChip
                    }
                    .buttonStyle(.plain)
                }
            }
            Divider().overlay(Palette.hairline)
            Toggle(isOn: $draft.sure) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sicura").typeStyle(.strong)
                    Text("Applica senza chiedermi conferma e segna il movimento come visto.")
                        .typeStyle(.caption)
                }
            }
            .tint(Palette.accent)
            .padding(.top, Spacing.medium)
        }
        .card()
    }

    /// The chosen category on a cobalt-soft chip, with its symbol; "Nessuna" when none is.
    @ViewBuilder private var categoryChip: some View {
        if let category = categories.category(id: draft.categoryID) {
            Chip(
                title: category.displayName,
                systemImage: categories.look(of: category.id)?.symbol,
                style: .soft)
        } else {
            Chip(title: "Nessuna", systemImage: "plus", style: .dashed)
        }
    }

    // MARK: Anteprima

    /// "23 movimenti sul telefono corrispondono": shows at once whether the rule is too wide.
    @ViewBuilder private var preview: some View {
        if let count = model.matchCount(of: draft) {
            let movements = count == 1 ? "1 movimento" : "\(count) movimenti"
            let verb = count == 1 ? "corrisponde" : "corrispondono"
            HStack(spacing: Spacing.medium) {
                Image(systemName: "eye").font(.system(size: 18, weight: .semibold))
                Text("\(Text(movements).bold()) sul telefono \(verb).")
            }
            .typeStyle(.body)
            .foregroundStyle(Palette.ink)
            .padding(Spacing.regular)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Palette.hairline)
            }
        }
    }

    // MARK: Helpers

    private func accountName(_ id: UUID?) -> String? {
        model.accounts.first { $0.id == id }?.displayName
    }

    /// A menu whose button is a chip showing the current choice.
    private func choice<Content: View>(
        _ title: String, selected: Bool = false, @ViewBuilder content: () -> Content
    ) -> some View {
        Menu {
            content()
        } label: {
            Chip(title: title, style: selected ? .selected : .normal)
        }
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
    }

    private func amountField(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .font(AppFont.text(14, weight: .semibold))
            .multilineTextAlignment(.trailing)
            .frame(width: 72)
            .inputField(height: 34)
            #if os(iOS)
                .keyboardType(.decimalPad)
            #endif
    }
}

extension View {
    /// A text field's box: white, a hairline border, the small radius.
    fileprivate func inputField(height: CGFloat) -> some View {
        textFieldStyle(.plain)
            .padding(.horizontal, Spacing.medium)
            .frame(height: height)
            .background(Palette.surface, in: .rect(cornerRadius: Radius.small))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.small)
                    .strokeBorder(Palette.ink.opacity(0.12))
            }
    }
}
