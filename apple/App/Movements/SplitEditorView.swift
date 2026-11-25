import SpiccioliCore
import SwiftUI

/// One piece of a movement in the split editor. The amount stays text, without its sign: the
/// movement gives it (every piece goes the same way).
struct PieceDraft: Identifiable, Equatable {
    /// An existing split's id, so an untouched piece stays what it was; new pieces get a new one.
    let id: UUID
    var amount = ""
    var kind: SplitKind? = .expense
    var categoryID: UUID?
    var transferAccountID: UUID?
    /// Only toward a manual account in another currency: what arrived there, without its sign
    /// (the opposite of the movement's).
    var arrived = ""
    /// Only on an expense or a refund: the trip or project it belongs to.
    var eventID: UUID?
    /// Not on a transfer: the months it counts in, when not only the month of its payment.
    var accrual: Accrual?
    /// Not edited here: kept as they were (the Core drops them if the kind no longer fits).
    var advance: Advance?
    var allocations: [RefundAllocation] = []

    init(id: UUID = UUID.v7(), amount: String = "") {
        self.id = id
        self.amount = amount
    }

    init(_ split: Split) {
        id = split.id
        amount = PieceDraft.text(of: split.amount)
        kind = split.kind
        categoryID = split.categoryID
        transferAccountID = split.transferAccountID
        arrived = split.transferAmount.map { abs($0).formatted(.number.grouping(.never)) } ?? ""
        eventID = split.eventID
        accrual = split.accrual
        advance = split.advance
        allocations = split.allocations
    }

    /// "200" for −200 €: what the user would type.
    static func text(of money: Money) -> String {
        abs(money.amount).formatted(.number.grouping(.never))
    }
}

/// The pieces of one movement while I split it.
struct SplitsDraft: Identifiable, Equatable {
    let movementID: UUID
    var pieces: [PieceDraft]

    var id: UUID { movementID }

    init(_ block: MovementBlock) {
        movementID = block.id
        pieces = block.splits.map(PieceDraft.init)
    }

    /// The pieces as splits of `movement`, signed like it (what arrived the other way); nil
    /// while an amount is not a number.
    func splits(of movement: Movement) -> [Split]? {
        var splits: [Split] = []
        for piece in pieces {
            guard let size = AccountsModel.parseAmount(piece.amount),
                let amount = try? Money(
                    movement.amount.isNegative ? -size : size, currency: movement.amount.currency)
            else { return nil }
            var arrived: Decimal?
            if !piece.arrived.isEmpty {
                guard let size = AccountsModel.parseAmount(piece.arrived) else { return nil }
                arrived = movement.amount.isNegative ? size : -size
            }
            splits.append(
                Split(
                    id: piece.id, amount: amount, kind: piece.kind, classifiedBy: .user,
                    categoryID: piece.categoryID, transferAccountID: piece.transferAccountID,
                    advance: piece.advance, allocations: piece.allocations,
                    eventID: piece.eventID, transferAmount: arrived, accrual: piece.accrual))
        }
        return splits
    }
}

/// Split a movement into pieces that mean different things: a −202 € withdrawal is 200 € moved
/// to Cash and 2 € of fee. The pieces must add up to the movement (rule 1).
struct SplitEditorView: View {
    let model: MovementsModel
    let categories: CategoriesModel
    let accounts: AccountsModel
    let block: MovementBlock
    @State var draft: SplitsDraft
    /// From the app's root (`.environment`): every screen that opens this editor is spared
    /// passing it along.
    @Environment(EventsModel.self) private var events
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let remainder = model.remainder(of: draft, in: block)
        Form {
            if let message = model.message {
                Text(message).font(.footnote).foregroundStyle(.orange)
            }
            Section {
                LabeledContent("Importo") { amount(block.movement.amount) }
                LabeledContent("Da ripartire") {
                    if let remainder {
                        amount(remainder)
                            .foregroundStyle(remainder.amount == 0 ? .green : .orange)
                    } else {
                        Text("Importo non valido").foregroundStyle(.orange)
                    }
                }
            }
            ForEach($draft.pieces) { $piece in
                Section {
                    pieceEditor($piece)
                } header: {
                    Text("Parte \(index(of: piece) + 1)")
                } footer: {
                    if draft.pieces.count > 1 {
                        Button("Togli questa parte", role: .destructive) {
                            draft.pieces.removeAll { $0.id == piece.id }
                        }
                        .font(.footnote)
                    }
                }
            }
            Section {
                Button("Aggiungi una parte", systemImage: "plus") {
                    let rest = remainder.map { $0.amount == 0 ? "" : PieceDraft.text(of: $0) }
                    draft.pieces.append(PieceDraft(amount: rest ?? ""))
                }
            }
        }
        .navigationTitle("Ripartisci")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Salva") {
                    if model.editSplits(draft, of: block, categories: categories.tree) {
                        dismiss()
                    }
                }
                .disabled(remainder?.amount != 0)
            }
        }
    }

    @ViewBuilder
    private func pieceEditor(_ piece: Binding<PieceDraft>) -> some View {
        TextField("Importo (es. 2,50)", text: piece.amount)
            #if os(iOS)
                .keyboardType(.decimalPad)
            #endif
        Picker("Natura", selection: piece.kind) {
            ForEach(SplitKind?.choices, id: \.self) { Text($0.label).tag($0) }
        }
        .onChange(of: piece.wrappedValue.kind) { _, kind in
            if categories.category(id: piece.wrappedValue.categoryID)?.kind != kind?.categoryKind {
                piece.wrappedValue.categoryID = nil
            }
            if kind != .transfer {
                piece.wrappedValue.transferAccountID = nil
                piece.wrappedValue.arrived = ""
            }
            if kind != .expense && kind != .refund { piece.wrappedValue.eventID = nil }
            if kind == .transfer || kind == nil { piece.wrappedValue.accrual = nil }
        }
        if piece.wrappedValue.kind == .transfer {
            Picker(
                block.movement.amount.isNegative ? "Verso il conto" : "Dal conto",
                selection: piece.transferAccountID
            ) {
                Text("Da dire").tag(UUID?.none)
                ForEach(accounts.active.filter { $0.id != block.movement.accountID }) { account in
                    Text(account.displayName).tag(UUID?.some(account.id))
                }
            }
            .onChange(of: piece.wrappedValue.transferAccountID) { _, target in
                // Prefilled from the receipt when the bank says it; I can always change it.
                let suggested = accounts.account(id: target).flatMap {
                    draft.pieces.count == 1 ? Transfers.suggestedAmount(for: block, to: $0) : nil
                }
                piece.wrappedValue.arrived = suggested.map(PieceDraft.text(of:)) ?? ""
            }
            if let target = accounts.account(id: piece.wrappedValue.transferAccountID),
                Transfers.asksWhatArrived(on: target, from: block.movement)
            {
                LabeledContent("Arrivati") {
                    HStack {
                        TextField("Quanto (es. 100)", text: piece.arrived)
                            .multilineTextAlignment(.trailing)
                            #if os(iOS)
                                .keyboardType(.decimalPad)
                            #endif
                        Text(target.currency).foregroundStyle(.secondary)
                    }
                }
                if piece.wrappedValue.arrived.isEmpty {
                    Text(
                        "Scrivi quanto è arrivato: finché manca, \(target.displayName) non si muove."
                    )
                    .font(.footnote).foregroundStyle(.orange)
                }
            }
        }
        if let categoryKind = piece.wrappedValue.kind?.categoryKind {
            NavigationLink {
                CategoryPicker(
                    categories: categories, kind: categoryKind,
                    selected: piece.wrappedValue.categoryID
                ) { piece.wrappedValue.categoryID = $0?.id }
            } label: {
                LabeledContent(
                    "Categoria",
                    value: categories.category(id: piece.wrappedValue.categoryID)?.displayName
                        ?? "Nessuna")
            }
        }
        if piece.wrappedValue.kind == .expense || piece.wrappedValue.kind == .refund {
            NavigationLink {
                EventPicker(model: events, selected: piece.wrappedValue.eventID) {
                    piece.wrappedValue.eventID = $0?.id
                }
            } label: {
                LabeledContent(
                    "Evento", value: events.event(id: piece.wrappedValue.eventID)?.name ?? "Nessuno"
                )
            }
        }
        if piece.wrappedValue.kind != nil && piece.wrappedValue.kind != .transfer {
            accrualEditor(piece)
        }
    }

    /// Competenza: the yearly car tax paid in March counts on twelve months in the summary.
    @ViewBuilder
    private func accrualEditor(_ piece: Binding<PieceDraft>) -> some View {
        let paidIn = CalendarMonth(containing: block.movement.date)
        Toggle(
            "Su più mesi",
            isOn: Binding(
                get: { piece.wrappedValue.accrual != nil },
                set: { on in
                    piece.wrappedValue.accrual = on ? Accrual(start: paidIn, months: 12) : nil
                }))
        if let accrual = piece.wrappedValue.accrual {
            Picker(
                "Dal mese",
                selection: Binding(
                    get: { accrual.start }, set: { piece.wrappedValue.accrual?.start = $0 })
            ) {
                ForEach(startChoices(around: paidIn, keeping: accrual.start), id: \.self) {
                    Text($0.displayName).tag($0)
                }
            }
            Stepper(
                "\(accrual.months) mesi",
                value: Binding(
                    get: { accrual.months }, set: { piece.wrappedValue.accrual?.months = $0 }),
                in: Accrual.allowedMonths)
            Text(accrualPreview(accrual, amount: piece.wrappedValue.amount))
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    /// A year before and after the payment, and the start already chosen if it is further.
    private func startChoices(around month: CalendarMonth, keeping start: CalendarMonth)
        -> [CalendarMonth]
    {
        Set((-12...12).map { month.adding(months: $0) } + [start]).sorted()
    }

    /// "12,12 € al mese, da marzo 2026 a febbraio 2027" (the first month's part).
    private func accrualPreview(_ accrual: Accrual, amount: String) -> String {
        let range = "da \(accrual.start.displayName) a \(accrual.end.displayName)"
        guard let size = AccountsModel.parseAmount(amount),
            let part = accrual.part(of: size, in: accrual.start)
        else { return range.prefix(1).uppercased() + range.dropFirst() }
        let currency = block.movement.amount.currency
        return part.formatted(.currency(code: currency)) + " al mese, " + range
    }

    private func index(of piece: PieceDraft) -> Int {
        draft.pieces.firstIndex { $0.id == piece.id } ?? 0
    }

    private func amount(_ money: Money) -> some View {
        Text(money.amount, format: .currency(code: money.currency)).monospacedDigit()
    }
}
