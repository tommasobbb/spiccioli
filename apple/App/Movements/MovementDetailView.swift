import SpiccioliCore
import SwiftUI

/// One movement: the amount on top, what it is (confirmed with one tap), the rare actions as a
/// list with a line each, and the bank's facts at the bottom.
struct MovementDetailView: View {
    let model: MovementsModel
    let categories: CategoriesModel
    let rules: RulesModel
    let accounts: AccountsModel
    let id: UUID
    @State private var newRule: RuleDraft?
    @State private var editing: TypedDraft?
    @State private var splitting: SplitsDraft?
    @State private var confirmingUnmerge = false
    @State private var confirmingUnlink = false
    @State private var matching: RefundMatch?
    @State private var pickingCategory = false
    @State private var pickingEvent = false
    @State private var renaming = false
    @State private var newTitle = ""
    /// From the app's root (`.environment`): the event of a split.
    @Environment(EventsModel.self) private var events

    var body: some View {
        if let block = model.block(id: id) {
            details(of: block)
        } else {
            EmptyState(
                title: "Movimento non più disponibile", text: "Forse è stato unito a un altro.")
        }
    }

    private func details(of block: MovementBlock) -> some View {
        let movement = block.movement
        let suggestions = model.suggestions(for: block)
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                hero(block)
                if let message = model.message {
                    Banner(problem: message)
                }
                if let reason = block.reviewReason {
                    VStack(alignment: .leading, spacing: Spacing.tight) {
                        Text("Da rivedere").typeStyle(.label)
                        Text(reason.explanation(categories: categories)).typeStyle(.body)
                    }
                    .card(.attention)
                }
                if !suggestions.isEmpty {
                    sectionTitle("Da confermare")
                    ForEach(suggestions) { suggestion in
                        SuggestionRow(suggestion: suggestion, model: model, accounts: accounts)
                            .card()
                    }
                }
                if movement.origin == .generated {
                    generatedHalf(block)
                } else {
                    MovementMeaningCard(
                        model: model, categories: categories, accounts: accounts, block: block,
                        onPickCategory: { pickingCategory = true },
                        onEditSplits: { splitting = SplitsDraft(block) })
                }
                if let part = movement.merge {
                    merged(with: part)
                }
                if let other = model.linkedHalf(of: movement.id) {
                    linked(with: other)
                }
                if movement.origin != .generated {
                    if let refund = block.refundSplit, !refund.allocations.isEmpty {
                        matchedRefund(block, refund)
                    }
                    actions(block)
                }
                sectionTitle("Dalla banca")
                bankFacts(block)
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.small)
        }
        .background(Palette.background)
        .screenTitle("Movimento")
        .toolbar {
            ToolbarItem(placement: .primaryAction) { moreMenu(block) }
        }
        .alert("Rinomina", isPresented: $renaming) {
            TextField(movement.counterparty ?? movement.description, text: $newTitle)
            Button("Salva") { model.setTitle(newTitle, for: id) }
            Button("Annulla", role: .cancel) {}
        } message: {
            Text("Vuoto: torna il nome della banca.")
        }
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
                    RefundMatchView(model: model, accounts: accounts, block: block, split: split)
                }
            }
        }
        .sheet(item: $newRule) { draft in
            NavigationStack {
                RuleEditorView(model: rules, categories: categories, draft: draft)
                    .task { await rules.observe() }
            }
        }
        .sheet(isPresented: $pickingCategory) {
            NavigationStack {
                categoryPicker(for: block)
                    .toolbar {
                        // The Mac cannot swipe a sheet away.
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Annulla") { pickingCategory = false }
                        }
                    }
            }
        }
        .sheet(isPresented: $pickingEvent) {
            NavigationStack {
                EventPicker(model: events, selected: block.splits.first?.eventID) { event in
                    editOnlySplit(of: block) { $0.eventID = event?.id }
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Annulla") { pickingEvent = false }
                    }
                }
            }
        }
    }

    // MARK: - Top

    /// The movement's name; without one (a Spesa rapida without "Dove?"), its category.
    private func title(of block: MovementBlock) -> String {
        if let name = block.movement.name { return name }
        if block.splits.count == 1,
            let category = categories.category(id: block.splits.first?.categoryID)
        {
            return category.displayName
        }
        return block.movement.displayTitle
    }

    /// Badge, name, "sab 22 nov · Fineco", the amount, and what waits on it.
    private func hero(_ block: MovementBlock) -> some View {
        let movement = block.movement
        return VStack(spacing: Spacing.small) {
            CategoryBadge(look: categories.look(of: block.splits), size: .large)
            Text(title(of: block))
                .font(AppFont.display(28, relativeTo: .title))
                .tracking(-0.6)
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
            Text(
                [
                    movement.date.startOfDay().formatted(
                        .dateTime.weekday(.abbreviated).day().month(.abbreviated)),
                    accounts.account(id: movement.accountID)?.displayName,
                ]
                .compactMap { $0 }.joined(separator: " · ")
            )
            .typeStyle(.caption)
            HeroAmount(
                money: movement.amount, size: 52,
                signed: block.splits.first?.kind != .transfer || block.splits.count > 1
            )
            .foregroundStyle(Palette.ink)
            .padding(.top, Spacing.tight)
            if let other = otherAmountsLine(movement) {
                Text(other).typeStyle(.caption)
            }
            HStack(spacing: Spacing.small) {
                if movement.review != .seen { Pill(title: "Da vedere", tone: .attention) }
                if movement.status == .pending { Pill(title: "In attesa", tone: .neutral) }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.tight)
    }

    /// "£8,45 · controvalore in arrivo": the other currencies under the amount.
    private func otherAmountsLine(_ movement: Movement) -> String? {
        var parts = movement.otherAmounts.map {
            $0.amount.formatted(.currency(code: $0.currency))
        }
        if movement.isAwaitingRate { parts.append("controvalore in arrivo") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func moreMenu(_ block: MovementBlock) -> some View {
        Menu {
            Button("Rinomina", systemImage: "pencil") {
                newTitle = block.movement.title ?? ""
                renaming = true
            }
            if block.isEditableByHand {
                Button("Modifica importo, data, conto", systemImage: "slider.horizontal.3") {
                    editing = TypedDraft(block)
                }
            }
            if block.movement.review != .seen {
                Button("Segna come visto", systemImage: "eye") { model.markSeen(id) }
            }
        } label: {
            Label("Altro", systemImage: "ellipsis")
        }
    }

    // MARK: - Rare actions

    /// Only the actions that apply: splitting, paying for others, several months, an event, a
    /// refund, a rule.
    private func actions(_ block: MovementBlock) -> some View {
        let single = block.splits.count == 1 ? block.splits.first : nil
        let several = block.splits.count > 1
        return DividedRows {
            if single != nil {
                actionButton(
                    "Dividi in parti", detail: "Es. spesa e prodotti per la casa",
                    systemImage: "arrow.triangle.branch"
                ) { splitting = SplitsDraft(block) }
            }
            ForEach(Array(block.splits.enumerated()), id: \.element.id) { index, split in
                if Advances.canPayForOthers(split) {
                    let piece = several ? "Parte \(index + 1)" : nil
                    NavigationLink {
                        AdvanceView(
                            model: model, categories: categories, accounts: accounts,
                            movementID: block.id, splitID: split.id, pieceName: piece)
                    } label: {
                        ActionRowLabel(
                            title: ["Ho pagato anche per altri", piece].compactMap { $0 }
                                .joined(separator: " · "),
                            systemImage: "person.2", detail: advanceDetail(split, block),
                            opensPage: true)
                    }
                    .buttonStyle(.plain)
                }
            }
            if let split = single, split.kind != nil, split.kind != .transfer {
                NavigationLink {
                    accrualView(block, split)
                } label: {
                    ActionRowLabel(
                        title: "Spalma su più mesi", systemImage: "calendar",
                        detail: split.accrual.map {
                            "\($0.months) mesi, da \($0.start.displayName)"
                        } ?? "Per assicurazioni, abbonamenti annuali", opensPage: true)
                }
                .buttonStyle(.plain)
            }
            if let split = single, split.kind == .expense || split.kind == .refund {
                actionButton(
                    "Aggiungi a un evento",
                    detail: events.event(id: split.eventID)?.name
                        ?? "Viaggi, matrimoni, traslochi",
                    systemImage: "airplane"
                ) { pickingEvent = true }
            }
            if let refund = block.refundSplit, refund.allocations.isEmpty {
                actionButton(
                    "È un rimborso? Di cosa?", detail: "Lo abbino a quello che ho anticipato",
                    systemImage: "arrow.uturn.backward"
                ) { match(block, refund) }
            }
            actionButton(
                "Crea una regola", detail: "La prossima volta lo classifico io",
                systemImage: "wand.and.stars"
            ) { newRule = rules.draft(from: block) }
        }
        .card(padding: Spacing.regular)
    }

    private func actionButton(
        _ title: String, detail: String, systemImage: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            ActionRowLabel(title: title, systemImage: systemImage, detail: detail, opensPage: true)
        }
        .buttonStyle(.plain)
    }

    /// "2 ti devono ancora 60,00 €", "Saldato"…; before anything is said, what the screen does.
    private func advanceDetail(_ split: Split, _ block: MovementBlock) -> String {
        guard split.advance != nil, let status = model.advanceStatus(of: split, in: block) else {
            return "Ti dico chi ti deve ancora"
        }
        switch status.state {
        case .settled: return "Saldato"
        case .closed: return "Chiuso: il resto è mio"
        case .open, .none:
            guard let missing = status.missing else { return "Non so ancora quanto" }
            let money = missing.amount.formatted(.currency(code: missing.currency))
            let owing = model.debtorStatus(of: split, in: block)
                .filter { ($0.missing?.amount ?? 0) > 0 }.count
            return owing > 0 ? "\(owing) ti devono ancora \(money)" : "Mi devono ancora \(money)"
        }
    }

    private func accrualView(_ block: MovementBlock, _ split: Split) -> some View {
        AccrualView(
            look: categories.look(of: [split]), title: block.movement.displayTitle,
            subtitle: block.subtitle(accounts: accounts),
            amount: (try? Money(abs(split.amount.amount), currency: split.amount.currency))
                ?? split.amount,
            paidIn: CalendarMonth(containing: block.movement.date), current: split.accrual
        ) { accrual in
            editOnlySplit(of: block) { $0.accrual = accrual }
        }
    }

    /// Changes the movement's only piece through the split editor's path (same checks).
    @discardableResult
    private func editOnlySplit(of block: MovementBlock, _ change: (inout PieceDraft) -> Void)
        -> Bool
    {
        var draft = SplitsDraft(block)
        guard draft.pieces.count == 1 else { return false }
        change(&draft.pieces[0])
        return model.editSplits(draft, of: block, categories: categories.tree)
    }

    private func match(_ block: MovementBlock, _ refund: Split) {
        model.message = nil
        matching = RefundMatch(movementID: block.id, splitID: refund.id)
    }

    /// A refund already matched: who sent it and the expenses it pays back.
    private func matchedRefund(_ block: MovementBlock, _ refund: Split) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Rimborso").typeStyle(.label)
                Spacer()
                if let sender = refund.personID {
                    Text("da \(model.person(sender)?.name ?? "qualcuno")").typeStyle(.caption)
                }
            }
            .padding(.bottom, Spacing.tight)
            ForEach(refund.allocations, id: \.expenseSplitID) { allocation in
                Divider().overlay(Palette.hairline)
                if let (expense, _) = model.expense(of: allocation) {
                    NavigationLink(value: expense.id) {
                        HStack(spacing: Spacing.medium) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Paga indietro: \(expense.movement.displayTitle)")
                                    .typeStyle(.strong)
                                Text(
                                    expense.movement.date.startOfDay().formatted(
                                        .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                                )
                                .typeStyle(.caption)
                            }
                            Spacer()
                            MoneyText(money: allocation.amount)
                                .font(AppFont.text(15, weight: .bold))
                            Chevron()
                        }
                        .rowPadding()
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                } else {
                    KeyValueRow("Una spesa che non c'è più", divider: false) {
                        MoneyText(money: allocation.amount)
                    }
                }
            }
            Divider().overlay(Palette.hairline)
            Button {
                match(block, refund)
            } label: {
                ActionRowLabel(title: "Cambia l'abbinamento", systemImage: "arrow.uturn.backward")
            }
            .buttonStyle(.plain)
        }
        .card()
    }

    // MARK: - Merged, linked, generated

    /// What I typed and the app took for this same payment: if it was not, separate them.
    private func merged(with part: MergedPart) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Unito con la tua spesa").typeStyle(.label).padding(.bottom, Spacing.small)
            KeyValueRow(part.counterparty ?? part.description) {
                Text(
                    "\(part.amount.amount.formatted(.currency(code: part.amount.currency))) · "
                        + part.date.startOfDay().formatted(.dateTime.day().month(.abbreviated))
                )
                .monospacedDigit()
            }
            Divider().overlay(Palette.hairline)
            Button {
                confirmingUnmerge = true
            } label: {
                ActionRowLabel(
                    title: "Separa", systemImage: "arrow.triangle.branch",
                    titleColor: Palette.destructive)
            }
            .buttonStyle(.plain)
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
        }
        .card()
    }

    /// The other half of this transfer, linked with a "yes": if it was not, unlink them.
    private func linked(with other: MovementBlock) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Giroconto collegato").typeStyle(.label).padding(.bottom, Spacing.small)
            KeyValueRow(
                accounts.account(id: other.movement.accountID)?.displayName ?? "Un altro conto"
            ) {
                Text(
                    "\(other.movement.amount.amount.formatted(.currency(code: other.movement.amount.currency))) · "
                        + other.movement.date.startOfDay().formatted(
                            .dateTime.day().month(.abbreviated))
                )
                .monospacedDigit()
            }
            Divider().overlay(Palette.hairline)
            Button {
                confirmingUnlink = true
            } label: {
                ActionRowLabel(
                    title: "Scollega", systemImage: "scissors", titleColor: Palette.destructive)
            }
            .buttonStyle(.plain)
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
        }
        .card()
    }

    /// The other half of a transfer: it follows the movement it comes from, so it is changed
    /// there, not here.
    private func generatedHalf(_ block: MovementBlock) -> some View {
        let other = accounts.account(id: block.splits.first?.transferAccountID)?.displayName
        return VStack(alignment: .leading, spacing: Spacing.small) {
            Text("Giroconto").typeStyle(.label)
            Text(
                (block.movement.amount.isNegative ? "Verso " : "Da ")
                    + (other ?? "un altro conto")
            )
            .typeStyle(.cardTitle)
            Text("L'ha creato l'app dal giroconto dell'altro conto: si cambia da lì.")
                .typeStyle(.caption)
        }
        .card()
    }

    // MARK: - From the bank

    private func bankFacts(_ block: MovementBlock) -> some View {
        let movement = block.movement
        let format = { (day: CalendarDay) in
            day.startOfDay().formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        }
        return VStack(spacing: 0) {
            KeyValueRow("Controparte", divider: false) { Text(movement.counterparty ?? "—") }
            KeyValueRow("Descrizione") { Text(movement.description).font(TypeStyle.caption.font) }
            KeyValueRow("Pagato il") { Text(format(movement.date)) }
            if let booked = movement.bookingDate {
                KeyValueRow("Contabilizzato il") { Text(format(booked)) }
            }
            KeyValueRow("Stato") {
                Text(movement.status == .pending ? "In attesa" : "Contabilizzato")
            }
            if let account = accounts.account(id: movement.accountID) {
                KeyValueRow("Conto") { Text(account.displayName) }
            }
            if movement.origin == .manual {
                KeyValueRow("Origine") {
                    Text(
                        movement.sourceRecordID == nil
                            ? "Segnato a mano" : "Segnato a mano, poi arrivato dalla banca")
                }
            }
        }
        .padding(.vertical, -Spacing.tight)
        .card()
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title).typeStyle(.section).padding(.top, Spacing.small)
    }

    // MARK: - Category

    /// Picking a category also says what the movement is (spending for money out, income for
    /// money in, while it is not classified yet).
    private func categoryPicker(for block: MovementBlock) -> some View {
        let split = block.splits.first
        let kind = split?.kind ?? (block.movement.amount.isNegative ? .expense : .income)
        return CategoryPicker(
            categories: categories, kind: kind.categoryKind ?? .expense,
            selected: split?.categoryID, title: "Che cos'è?",
            subtitle: block.subtitle(accounts: accounts),
            remember: .rule(for: block, as: kind, in: rules)
        ) { category, remember in
            model.classify(
                block.id, as: kind, category: category,
                transferAccountID: split?.transferAccountID,
                transferAmount: split?.transferAmount, remember: remember)
        }
    }
}
