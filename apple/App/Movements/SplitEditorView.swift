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

/// Ripartisci: split a movement into pieces that mean different things (a −202 € withdrawal is
/// 200 € moved to Cash and 2 € of fee). The bar on top says at once whether it adds up: "Da
/// ripartire" turns lime at zero (rule 1). Each piece is a card: category, amount, and chips
/// for its nature, event and months.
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

    /// One colour per piece, in order, for the bar and the piece's square (charts may use the
    /// category pastels).
    private static let colors: [CategoryPastel] = [
        .cobalt, .lime, .butter, .mint, .lilac, .rose, .peach,
    ]

    private var currency: String { block.movement.amount.currency }

    var body: some View {
        let remainder = model.remainder(of: draft, in: block)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let message = model.message {
                    Text(message).typeStyle(.caption).card(.attention)
                }
                summary(remainder)
                ForEach($draft.pieces) { $piece in
                    pieceCard($piece)
                }
                Button("Aggiungi una parte", systemImage: "plus") {
                    let rest = remainder.map { $0.amount == 0 ? "" : PieceDraft.text(of: $0) }
                    withAnimation(.snappy) { draft.pieces.append(PieceDraft(amount: rest ?? "")) }
                }
                .buttonStyle(.dashed)
                Button("Salva") {
                    if model.editSplits(draft, of: block, categories: categories.tree) {
                        dismiss()
                    }
                }
                .buttonStyle(.primary(.regular, fullWidth: true))
                .disabled(remainder?.amount != 0)
                .padding(.top, Spacing.small)
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.small)
        }
        .scrollDismissesKeyboard(.immediately)
        .background(Palette.background)
        .screenTitle("Ripartisci")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
        }
    }

    // MARK: - The top card

    /// The movement, a bar of its pieces, and what is left to split.
    private func summary(_ remainder: Money?) -> some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            HStack {
                Text(block.movement.displayTitle).typeStyle(.strong).lineLimit(1)
                Spacer()
                MoneyText(money: block.movement.amount, tone: .flow)
                    .font(AppFont.text(15, weight: .bold))
            }
            bar
            HStack {
                Text("Da ripartire").typeStyle(.strong)
                Spacer()
                if let remainder {
                    if remainder.amount == 0 {
                        Pill(title: "✓ \(format(remainder))", tone: .positive)
                    } else {
                        MoneyText(money: remainder).font(AppFont.text(15, weight: .bold))
                    }
                } else {
                    Pill(title: "Importo non valido", tone: .attention)
                }
            }
        }
        .card()
    }

    /// Each piece's share of the movement, in its colour; what is not split stays empty.
    private var bar: some View {
        let total = abs(block.movement.amount.amount)
        let sizes = draft.pieces.map { AccountsModel.parseAmount($0.amount).map(abs) ?? 0 }
        return GeometryReader { proxy in
            HStack(spacing: 2) {
                ForEach(Array(sizes.enumerated()), id: \.offset) { index, size in
                    let share =
                        total > 0 ? min(1, NSDecimalNumber(decimal: size / total).doubleValue) : 0
                    Self.colors[index % Self.colors.count].color
                        .frame(width: max(0, proxy.size.width * share - 2))
                }
            }
        }
        .frame(height: 14)
        .background(Palette.fill)
        .clipShape(.capsule)
        .animation(.snappy, value: sizes)
    }

    // MARK: - A piece

    private func pieceCard(_ piece: Binding<PieceDraft>) -> some View {
        let index = index(of: piece.wrappedValue)
        let value = piece.wrappedValue
        return VStack(alignment: .leading, spacing: Spacing.medium) {
            HStack(spacing: Spacing.small) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Self.colors[index % Self.colors.count].color)
                    .frame(width: 12, height: 12)
                Text("Parte \(index + 1)").typeStyle(.strong)
                Spacer()
                if draft.pieces.count > 1 {
                    Button("Togli") {
                        withAnimation(.snappy) { draft.pieces.removeAll { $0.id == value.id } }
                    }
                    .font(AppFont.text(13, weight: .semibold))
                    .foregroundStyle(Palette.muted)
                    .buttonStyle(.plain)
                }
            }
            HStack(spacing: Spacing.medium) {
                categoryButton(piece)
                Spacer(minLength: Spacing.small)
                AmountField(text: piece.amount, currency: currency)
            }
            FlowLayout {
                kindMenu(piece)
                if value.kind == .transfer {
                    accountMenu(piece)
                }
                if value.kind == .expense || value.kind == .refund {
                    eventChip(piece)
                }
                if value.kind != nil && value.kind != .transfer {
                    accrualChip(piece)
                }
            }
            if value.kind == .transfer {
                arrived(piece)
            }
        }
        .card()
    }

    /// Badge and category: opens the picker when the nature has categories.
    @ViewBuilder
    private func categoryButton(_ piece: Binding<PieceDraft>) -> some View {
        let value = piece.wrappedValue
        let label = HStack(spacing: 10) {
            CategoryBadge(look: look(of: value), size: .small)
            Text(name(of: value)).typeStyle(.strong).lineLimit(2)
        }
        if let categoryKind = value.kind?.categoryKind {
            NavigationLink {
                CategoryPicker(
                    categories: categories, kind: categoryKind, selected: value.categoryID
                ) { piece.wrappedValue.categoryID = $0?.id }
            } label: {
                label.contentShape(.rect)
            }
            .buttonStyle(.plain)
        } else {
            label
        }
    }

    private func name(of piece: PieceDraft) -> String {
        if let path = categories.path(of: piece.categoryID) { return path }
        switch piece.kind {
        case .transfer: return "Giroconto"
        case nil: return "Da classificare"
        default: return "Scegli la categoria"
        }
    }

    private func look(of piece: PieceDraft) -> CategoryLook {
        categories.look(of: [
            Split(
                id: piece.id, amount: block.movement.amount, kind: piece.kind,
                classifiedBy: .user, categoryID: piece.categoryID)
        ])
    }

    /// "Spesa ⌄": the nature. What no longer fits the new one goes (category, account, event,
    /// months).
    private func kindMenu(_ piece: Binding<PieceDraft>) -> some View {
        Menu {
            ForEach(SplitKind?.choices, id: \.self) { kind in
                Button(kind.label) { setKind(kind, of: piece) }
            }
        } label: {
            Chip(title: piece.wrappedValue.kind.label, systemImage: "chevron.down")
        }
        .buttonStyle(.plain)
    }

    private func setKind(_ kind: SplitKind?, of piece: Binding<PieceDraft>) {
        var value = piece.wrappedValue
        value.kind = kind
        if categories.category(id: value.categoryID)?.kind != kind?.categoryKind {
            value.categoryID = nil
        }
        if kind != .transfer {
            value.transferAccountID = nil
            value.arrived = ""
        }
        if kind != .expense && kind != .refund { value.eventID = nil }
        if kind == .transfer || kind == nil { value.accrual = nil }
        piece.wrappedValue = value
    }

    /// "Verso Revolut": the other account of a transfer piece.
    private func accountMenu(_ piece: Binding<PieceDraft>) -> some View {
        let outflow = block.movement.amount.isNegative
        let target = accounts.account(id: piece.wrappedValue.transferAccountID)
        return Menu {
            Button("Da dire") { setTarget(nil, of: piece) }
            ForEach(accounts.active.filter { $0.id != block.movement.accountID }) { account in
                Button(account.displayName) { setTarget(account.id, of: piece) }
            }
        } label: {
            Chip(
                title: target.map { (outflow ? "Verso " : "Da ") + $0.displayName }
                    ?? (outflow ? "Verso il conto" : "Dal conto"),
                systemImage: "arrow.left.arrow.right",
                style: target == nil ? .dashed : .soft)
        }
        .buttonStyle(.plain)
    }

    /// Prefilled from the receipt when the bank says it; I can always change it.
    private func setTarget(_ target: UUID?, of piece: Binding<PieceDraft>) {
        piece.wrappedValue.transferAccountID = target
        let suggested = accounts.account(id: target).flatMap {
            draft.pieces.count == 1 ? Transfers.suggestedAmount(for: block, to: $0) : nil
        }
        piece.wrappedValue.arrived = suggested.map(PieceDraft.text(of:)) ?? ""
    }

    /// "Arrivati" on a manual account in another currency, and why it matters while empty.
    @ViewBuilder
    private func arrived(_ piece: Binding<PieceDraft>) -> some View {
        if let target = accounts.account(id: piece.wrappedValue.transferAccountID),
            Transfers.asksWhatArrived(on: target, from: block.movement)
        {
            HStack {
                Text("Arrivati").typeStyle(.strong)
                Spacer()
                AmountField(text: piece.arrived, currency: target.currency)
            }
            if piece.wrappedValue.arrived.isEmpty {
                Text("Scrivi quanto è arrivato: finché manca, \(target.displayName) non si muove.")
                    .typeStyle(.caption)
                    .padding(Spacing.small)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.attentionTint, in: .rect(cornerRadius: Radius.small))
            }
        }
    }

    /// "Evento" dashed while there is none; the event's name once chosen.
    private func eventChip(_ piece: Binding<PieceDraft>) -> some View {
        let event = events.event(id: piece.wrappedValue.eventID)
        return NavigationLink {
            EventPicker(model: events, selected: piece.wrappedValue.eventID) {
                piece.wrappedValue.eventID = $0?.id
            }
        } label: {
            Chip(
                title: event?.name ?? "Evento", systemImage: "airplane",
                style: event == nil ? .dashed : .soft)
        }
        .buttonStyle(.plain)
    }

    /// "Su più mesi" dashed while it counts in its month only; "12 mesi" once spread.
    private func accrualChip(_ piece: Binding<PieceDraft>) -> some View {
        let value = piece.wrappedValue
        let index = index(of: value)
        let size = AccountsModel.parseAmount(value.amount).map(abs) ?? 0
        let money = (try? Money(size, currency: currency)) ?? block.movement.amount
        let signed = block.movement.amount.isNegative ? -money : money
        return NavigationLink {
            AccrualView(
                look: look(of: value),
                title: "\(block.movement.displayTitle) · Parte \(index + 1)",
                subtitle: block.subtitle(amount: signed, accounts: accounts),
                amount: money, paidIn: CalendarMonth(containing: block.movement.date),
                current: value.accrual
            ) { accrual in
                // Written into the draft: it is saved with the other pieces.
                piece.wrappedValue.accrual = accrual
                return true
            }
        } label: {
            Chip(
                title: value.accrual.map { "\($0.months) mesi" } ?? "Su più mesi",
                systemImage: "calendar", style: value.accrual == nil ? .dashed : .soft)
        }
        .buttonStyle(.plain)
    }

    private func index(of piece: PieceDraft) -> Int {
        draft.pieces.firstIndex { $0.id == piece.id } ?? 0
    }

    private func format(_ money: Money) -> String {
        money.amount.formatted(.currency(code: money.currency))
    }
}
