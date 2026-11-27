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
    @State private var splitting: SplitsDraft?
    @State private var confirmingUnmerge = false
    @State private var confirmingUnlink = false
    @State private var matching: RefundMatch?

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
                if let original = movement.shownOriginalAmount {
                    LabeledContent("Importo originale") { MoneyText(money: original) }
                }
                if let base = movement.shownBaseAmount {
                    LabeledContent("Controvalore") { MoneyText(money: base) }
                } else if movement.isAwaitingRate {
                    LabeledContent("Controvalore", value: "In arrivo al prossimo aggiornamento")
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
            if let reason = block.reviewReason {
                Section("Da rivedere") {
                    Text(reason.explanation(categories: categories))
                }
            }
            let suggestions = model.suggestions(for: block)
            if !suggestions.isEmpty {
                Section("Da confermare") {
                    ForEach(suggestions) { suggestion in
                        SuggestionRow(suggestion: suggestion, model: model, accounts: accounts)
                    }
                }
            }
            if let part = movement.merge {
                merged(with: part)
            }
            if let other = model.linkedHalf(of: movement.id) {
                linked(with: other)
            }
            Section("Titolo") {
                TextField(movement.counterparty ?? movement.description, text: $title)
                    .onSubmit { model.setTitle(title, for: id) }
            }
            if movement.origin == .generated {
                generatedHalf(block)
            } else {
                classification(of: block)
                advanceSections(of: block)
                if let refund = block.refundSplit {
                    refundSection(block, refund)
                }
                Section {
                    Button("Crea regola da questo movimento", systemImage: "wand.and.stars") {
                        newRule = rules.draft(from: block)
                    }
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
        .sheet(item: $splitting) { draft in
            NavigationStack {
                SplitEditorView(
                    model: model, categories: categories, accounts: accounts, block: block,
                    draft: draft)
            }
        }
        .sheet(item: $matching) { match in
            NavigationStack {
                if let split = block.splits.first(where: { $0.id == match.splitID }) {
                    RefundMatchView(model: model, block: block, split: split)
                }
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

    /// What I typed and the app took for this same payment: if it was not, separate them.
    private func merged(with part: MergedPart) -> some View {
        Section {
            LabeledContent(part.counterparty ?? part.description) {
                VStack(alignment: .trailing) {
                    Text(part.amount.amount, format: .currency(code: part.amount.currency))
                        .monospacedDigit()
                    Text(part.date.startOfDay().formatted(date: .abbreviated, time: .omitted))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Button("Separa", systemImage: "arrow.triangle.branch", role: .destructive) {
                confirmingUnmerge = true
            }
            .confirmationDialog(
                "Non sono lo stesso pagamento?", isPresented: $confirmingUnmerge,
                titleVisibility: .visible
            ) {
                Button("Separa", role: .destructive) { model.unmerge(id) }
            } message: {
                Text(
                    "Tornano due movimenti: la tua classificazione resta sulla spesa segnata a "
                        + "mano, la riga della banca torna nell'Inbox. Non verranno più uniti.")
            }
        } header: {
            Text("Unito con la tua spesa")
        }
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
                        set: {
                            model.classify(
                                id, as: $0, category: category,
                                transferAccountID: split.transferAccountID,
                                transferAmount: split.transferAmount)
                        })
                ) {
                    ForEach(SplitKind?.choices, id: \.self) { Text($0.label).tag($0) }
                }
                if split.kind == .transfer {
                    Picker(
                        block.movement.amount.isNegative ? "Verso il conto" : "Dal conto",
                        selection: Binding(
                            get: { split.transferAccountID },
                            set: { target in
                                model.classify(
                                    id, as: .transfer, category: nil, transferAccountID: target,
                                    transferAmount: accounts.account(id: target).flatMap {
                                        Transfers.suggestedAmount(for: block, to: $0)?.amount
                                    })
                            })
                    ) {
                        Text("Da dire").tag(UUID?.none)
                        ForEach(otherAccounts(than: block.movement.accountID)) { account in
                            Text(account.displayName).tag(UUID?.some(account.id))
                        }
                    }
                    arrived(split, of: block)
                }
                if let categoryKind = split.kind?.categoryKind {
                    NavigationLink {
                        CategoryPicker(
                            categories: categories, kind: categoryKind, selected: split.categoryID,
                            remember: .rule(for: block, as: split.kind, in: rules)
                        ) { model.classify(id, as: split.kind, category: $0) }
                    } label: {
                        LabeledContent("Categoria", value: category?.displayName ?? "Nessuna")
                    }
                }
                Button("Dividi in più parti", systemImage: "square.split.2x1") {
                    splitting = SplitsDraft(block)
                }
            } else {
                ForEach(block.splits) { split in
                    LabeledContent(
                        [
                            split.kind.label,
                            categories.category(id: split.categoryID)?.displayName,
                            accounts.account(id: split.transferAccountID).map { target in
                                let arrived = Transfers.arrived(split, on: target).map {
                                    " (\($0.amount.formatted(.currency(code: $0.currency))))"
                                }
                                return "→ \(target.displayName)\(arrived ?? "")"
                            },
                        ]
                        .compactMap { $0 }.joined(separator: " · ")
                    ) {
                        Text(split.amount.amount, format: .currency(code: split.amount.currency))
                            .monospacedDigit()
                    }
                }
                Button("Modifica le parti", systemImage: "square.split.2x1") {
                    splitting = SplitsDraft(block)
                }
            }
        }
    }

    /// "Per altri" on every expense of money that went out: paid for others too, and the
    /// refunds that came back for it.
    @ViewBuilder
    private func advanceSections(of block: MovementBlock) -> some View {
        let several = block.splits.count > 1
        ForEach(Array(block.splits.enumerated()), id: \.element.id) { index, split in
            if Advances.canPayForOthers(split) {
                AdvanceSection(
                    model: model, block: block, split: split,
                    pieceName: several ? "Parte \(index + 1)" : nil)
            }
        }
    }

    /// Money that came in: is it a refund, and of what? The expenses it pays back, each with
    /// its amount, and the way to match it (again).
    private func refundSection(_ block: MovementBlock, _ refund: Split) -> some View {
        Section {
            if let sender = refund.personID {
                LabeledContent("Da", value: model.person(sender)?.name ?? "Qualcuno")
            }
            ForEach(refund.allocations, id: \.expenseSplitID) { allocation in
                if let (expense, _) = model.expense(of: allocation) {
                    NavigationLink(value: expense.id) {
                        LabeledContent {
                            MoneyText(money: allocation.amount)
                        } label: {
                            Text("Paga indietro: \(expense.movement.displayTitle)")
                            Text(
                                expense.movement.date.startOfDay().formatted(
                                    date: .abbreviated, time: .omitted))
                        }
                    }
                } else {
                    LabeledContent("Una spesa che non c'è più") {
                        MoneyText(money: allocation.amount)
                    }
                }
            }
            Button(
                refund.allocations.isEmpty ? "È un rimborso? Di cosa?" : "Cambia l'abbinamento",
                systemImage: "arrow.uturn.backward.circle"
            ) {
                model.message = nil
                matching = RefundMatch(movementID: block.id, splitID: refund.id)
            }
        } header: {
            Text("Rimborso")
        }
    }

    /// The other half of this transfer, linked with a "yes": if it was not, unlink them.
    private func linked(with other: MovementBlock) -> some View {
        Section {
            LabeledContent(
                accounts.account(id: other.movement.accountID)?.displayName ?? "Un altro conto"
            ) {
                VStack(alignment: .trailing) {
                    Text(
                        other.movement.amount.amount,
                        format: .currency(code: other.movement.amount.currency)
                    )
                    .monospacedDigit()
                    Text(
                        other.movement.date.startOfDay().formatted(
                            date: .abbreviated, time: .omitted)
                    )
                    .font(.caption).foregroundStyle(.secondary)
                }
            }
            Button("Scollega", systemImage: "scissors", role: .destructive) {
                confirmingUnlink = true
            }
            .confirmationDialog(
                "Non sono lo stesso giroconto?", isPresented: $confirmingUnlink,
                titleVisibility: .visible
            ) {
                Button("Scollega", role: .destructive) { model.unlink(id) }
            } message: {
                Text(
                    "Le due metà non saranno più collegate: tornano da classificare, nell'Inbox. "
                        + "Non verranno più proposte insieme.")
            }
        } header: {
            Text("Giroconto collegato")
        }
    }

    /// The other half of a transfer: it follows the movement it comes from, so it is changed
    /// there, not here.
    private func generatedHalf(_ block: MovementBlock) -> some View {
        Section {
            LabeledContent(
                block.movement.amount.isNegative ? "Giroconto verso" : "Giroconto da",
                value: accounts.account(id: block.splits.first?.transferAccountID)?.displayName
                    ?? "Un altro conto")
        } header: {
            Text("Classificazione")
        } footer: {
            Text("L'ha creato l'app dal giroconto dell'altro conto: si cambia da lì.")
        }
    }

    /// What arrived on a manual account in another currency (a withdrawal abroad): written in
    /// the split editor, prefilled from the bank's original amount when it says it.
    @ViewBuilder
    private func arrived(_ split: Split, of block: MovementBlock) -> some View {
        if let target = accounts.account(id: split.transferAccountID),
            Transfers.asksWhatArrived(on: target, from: block.movement)
        {
            if let arrived = Transfers.arrived(split, on: target) {
                LabeledContent("Arrivati") { MoneyText(money: arrived) }
            } else {
                Button("Scrivi quanto è arrivato", systemImage: "pencil") {
                    splitting = SplitsDraft(block)
                }
            }
        }
    }

    /// Where a transfer from `accountID` can go: every other account still in use.
    private func otherAccounts(than accountID: UUID) -> [Account] {
        accounts.active.filter { $0.id != accountID }
    }
}
