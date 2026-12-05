import SpiccioliCore
import SwiftUI

/// One movement: the amount on top, what it is (confirmed with one tap), what is already set on it,
/// the rare actions still possible, and the bank's facts at the bottom. Each group under a small
/// label, like a settings page.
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
                    sectionLabel("Da confermare")
                    ForEach(suggestions) { suggestion in
                        SuggestionRow(suggestion: suggestion, model: model, accounts: accounts)
                            .card()
                    }
                }
                if movement.origin == .generated {
                    generatedHalf(block)
                } else {
                    sectionLabel("Che cos'è")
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
                    let extras = Extras(block)
                    if extras.isSomethingSet {
                        sectionLabel("Già impostato")
                        settled(block, extras)
                    }
                    sectionLabel("Puoi anche")
                    possible(block, extras)
                }
                sectionLabel("Dalla banca")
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

    /// Badge on a halo of its pastel, name, the amount, then the day, the account and what
    /// waits on it as small chips.
    private func hero(_ block: MovementBlock) -> some View {
        let movement = block.movement
        return VStack(spacing: Spacing.small) {
            badge(categories.look(of: block.splits))
            Text(title(of: block))
                .font(AppFont.display(28, relativeTo: .title))
                .tracking(-0.6)
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
            HeroAmount(
                money: movement.amount, size: 48,
                signed: block.splits.first?.kind != .transfer || block.splits.count > 1
            )
            .foregroundStyle(Palette.ink)
            if let other = otherAmountsLine(movement) {
                Text(other).typeStyle(.caption)
            }
            // One line when it fits, else one chip under the other.
            ViewThatFits {
                HStack(spacing: Spacing.small) { facts(movement) }
                VStack(spacing: 6) { facts(movement) }
            }
            .padding(.top, Spacing.tight)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.tight)
    }

    /// The large badge with a white ring, on a soft circle of its own pastel, and a sparkle.
    private func badge(_ look: CategoryLook) -> some View {
        CategoryBadge(look: look, size: .large)
            .padding(4)
            .background(Palette.background, in: .rect(cornerRadius: 22))
            .frame(width: 140, height: 108)
            .background {
                Circle().fill(look.badge.opacity(0.55)).frame(width: 96, height: 96)
            }
            .overlay(alignment: .topTrailing) {
                Doodle.sparkle(size: 22).padding(.trailing, 8)
            }
    }

    /// "sab 22 nov", "Fineco", "Da vedere", "In attesa".
    @ViewBuilder
    private func facts(_ movement: Movement) -> some View {
        Chip(
            title: movement.date.startOfDay().formatted(
                .dateTime.weekday(.abbreviated).day().month(.abbreviated)),
            systemImage: "calendar")
        if let account = accounts.account(id: movement.accountID) {
            Chip(title: account.displayName)
        }
        if movement.review != .seen { Pill(title: "Da vedere", tone: .attention) }
        if movement.status == .pending { Pill(title: "In attesa", tone: .neutral) }
    }

    /// "£8,45 · controvalore in arrivo": the other currencies under the amount.
    private func otherAmountsLine(_ movement: Movement) -> String? {
        var parts = movement.otherAmounts.map { $0.shown() }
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

    /// What is already set: paying for others (with what came back), several months, an event,
    /// the expenses a refund pays back.
    @ViewBuilder
    private func settled(_ block: MovementBlock, _ extras: Extras) -> some View {
        if extras.hasSettledRows {
            DividedRows {
                ForEach(extras.advances.filter { $0.split.advance != nil }, id: \.split.id) {
                    advanceRow(block, $0.split, piece: $0.piece)
                }
                if let split = extras.single, extras.hasAccrual { accrualRow(block, split) }
                if let split = extras.single, extras.hasEvent { eventRow(split) }
            }
            .card(padding: Spacing.regular)
        }
        if let refund = extras.matchedRefund {
            matchedRefund(block, refund)
        }
    }

    /// Only the actions that apply and are not set yet: splitting, paying for others, several
    /// months, an event, a refund, a rule.
    private func possible(_ block: MovementBlock, _ extras: Extras) -> some View {
        DividedRows {
            if extras.single != nil {
                actionButton(
                    "Dividi in parti", detail: "Es. spesa e prodotti per la casa",
                    systemImage: "arrow.triangle.branch", tint: .mint
                ) { splitting = SplitsDraft(block) }
            }
            ForEach(extras.advances.filter { $0.split.advance == nil }, id: \.split.id) {
                advanceRow(block, $0.split, piece: $0.piece)
            }
            if let split = extras.single, extras.canAccrue, !extras.hasAccrual {
                accrualRow(block, split)
            }
            if let split = extras.single, extras.canEvent, !extras.hasEvent { eventRow(split) }
            if let refund = block.refundSplit, refund.allocations.isEmpty {
                actionButton(
                    "È un rimborso? Di cosa?", detail: "Lo abbino a quello che ho anticipato",
                    systemImage: "arrow.uturn.backward", tint: .lime
                ) { match(block, refund) }
            }
            actionButton(
                "Crea una regola", detail: "La prossima volta lo classifico io",
                systemImage: "wand.and.stars", tint: .lilac
            ) { newRule = rules.draft(from: block) }
        }
        .card(padding: Spacing.regular)
    }

    /// "Ho pagato anche per altri" before, "Pagato anche per altri" with a lime bar of what came
    /// back after.
    @ViewBuilder
    private func advanceRow(_ block: MovementBlock, _ split: Split, piece: String?) -> some View {
        let isSet = split.advance != nil
        NavigationLink {
            AdvanceView(
                model: model, categories: categories, accounts: accounts,
                movementID: block.id, splitID: split.id, pieceName: piece)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                ActionRowLabel(
                    title: [isSet ? "Pagato anche per altri" : "Ho pagato anche per altri", piece]
                        .compactMap { $0 }.joined(separator: " · "),
                    systemImage: "person.2", detail: advanceDetail(split, block), tint: .peach,
                    opensPage: true)
                if isSet, let progress = advanceProgress(split, block) {
                    ProgressBar(value: progress).padding(.bottom, Spacing.medium)
                }
            }
        }
        .buttonStyle(.plain)
    }

    /// What came back of what I expect, 0...1; nil while I don't know how much.
    private func advanceProgress(_ split: Split, _ block: MovementBlock) -> Double? {
        guard let status = model.advanceStatus(of: split, in: block),
            let expected = status.expected, expected.amount > 0
        else { return nil }
        return NSDecimalNumber(decimal: status.refunded.amount / expected.amount).doubleValue
    }

    private func accrualRow(_ block: MovementBlock, _ split: Split) -> some View {
        NavigationLink {
            accrualView(block, split)
        } label: {
            ActionRowLabel(
                title: split.accrual == nil ? "Spalma su più mesi" : "Su più mesi",
                systemImage: "calendar",
                detail: split.accrual.map { "\($0.months) mesi, da \($0.start.displayName)" }
                    ?? "Per assicurazioni, abbonamenti annuali", tint: .cobalt, opensPage: true)
        }
        .buttonStyle(.plain)
    }

    private func eventRow(_ split: Split) -> some View {
        let event = events.event(id: split.eventID)
        return actionButton(
            event == nil ? "Aggiungi a un evento" : "Evento",
            detail: event?.name ?? "Viaggi, matrimoni, traslochi",
            systemImage: "airplane", tint: .butter
        ) { pickingEvent = true }
    }

    private func actionButton(
        _ title: String, detail: String, systemImage: String, tint: CategoryPastel,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            ActionRowLabel(
                title: title, systemImage: systemImage, detail: detail, tint: tint,
                opensPage: true)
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
            let money = missing.shown()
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
                    "\(part.amount.shown()) · "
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
                    "\(other.movement.amount.shown()) · "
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

    /// What the bank said. The day and the account are already at the top; the raw description
    /// sits in its own box, in a typewriter face, as it came.
    private func bankFacts(_ block: MovementBlock) -> some View {
        let movement = block.movement
        return VStack(spacing: 0) {
            KeyValueRow("Controparte", divider: false) { Text(movement.counterparty ?? "—") }
            if let booked = movement.bookingDate {
                KeyValueRow("Contabilizzato il") {
                    Text(
                        booked.startOfDay().formatted(
                            .dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                }
            }
            KeyValueRow("Stato") {
                Text(movement.status == .pending ? "In attesa" : "Contabilizzato")
            }
            if movement.origin == .manual {
                KeyValueRow("Origine") {
                    Text(
                        movement.sourceRecordID == nil
                            ? "Segnato a mano" : "Segnato a mano, poi arrivato dalla banca")
                }
            }
            KeyValueRow("Descrizione") { EmptyView() }
            Text(movement.description)
                .font(AppFont.mono())
                .foregroundStyle(Palette.muted)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Spacing.medium)
                .padding(.vertical, 10)
                .background(Palette.fill.opacity(0.7), in: .rect(cornerRadius: 12))
        }
        .padding(.top, -Spacing.tight)
        .card()
    }

    /// "CHE COS'È": a small label over a group, as in a settings page.
    private func sectionLabel(_ title: String) -> some View {
        Text(title).typeStyle(.label)
            .padding(.horizontal, 2)
            .padding(.top, 6)
            .padding(.bottom, -6)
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

/// Which rare actions a movement has, and which of them are already set: they show in "Già
/// impostato" once set, in "Puoi anche" before.
private struct Extras {
    /// The movement's only piece; nil with several.
    let single: Split?
    /// The pieces I can pay for others, with "Parte 2" when there are several.
    let advances: [(piece: String?, split: Split)]
    let canAccrue: Bool
    let canEvent: Bool
    let matchedRefund: Split?

    init(_ block: MovementBlock) {
        let single = block.splits.count == 1 ? block.splits.first : nil
        let several = block.splits.count > 1
        self.single = single
        advances = block.splits.enumerated()
            .filter { Advances.canPayForOthers($0.element) }
            .map { (several ? "Parte \($0.offset + 1)" : nil, $0.element) }
        canAccrue = single.map { $0.kind != nil && $0.kind != .transfer } ?? false
        canEvent = single.map { $0.kind == .expense || $0.kind == .refund } ?? false
        matchedRefund = block.refundSplit.flatMap { $0.allocations.isEmpty ? nil : $0 }
    }

    var hasAccrual: Bool { canAccrue && single?.accrual != nil }
    var hasEvent: Bool { canEvent && single?.eventID != nil }
    var hasSettledRows: Bool {
        hasAccrual || hasEvent || advances.contains { $0.split.advance != nil }
    }
    var isSomethingSet: Bool { hasSettledRows || matchedRefund != nil }
}
