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

    @State private var pickingDay = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let message = model.message {
                    Banner(problem: message)
                }
                PillSegmented(selection: $draft.isOutflow, options: [true, false]) {
                    $0 ? "Uscita" : "Entrata"
                }
                amountCard
                whenAndWhere
                Text("Cos'è").typeStyle(.section).padding(.top, Spacing.small)
                whatItIs
                if draft.editing != nil {
                    Button {
                        if let id = draft.editing, model.deleteTyped(id) { dismiss() }
                    } label: {
                        ActionRowLabel(
                            title: "Elimina movimento", systemImage: "trash",
                            titleColor: Palette.destructive)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, Spacing.regular)
                    .card(padding: 0)
                    .padding(.top, Spacing.small)
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.small)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.background)
        .safeAreaInset(edge: .bottom) {
            Button("Salva", action: save)
                .buttonStyle(.primary(.regular, fullWidth: true))
                .keyboardShortcut(.defaultAction)
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.small)
                .background(Palette.background)
        }
        .screenTitle(draft.editing == nil ? "Nuovo movimento" : "Modifica")
        .onChange(of: draft.kind) { _, kind in
            if categories.category(id: draft.categoryID)?.kind != kind?.categoryKind {
                draft.categoryID = nil
            }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
        }
        .sheet(isPresented: $pickingDay) { dayPicker }
    }

    private func save() {
        if model.saveTyped(
            draft, account: accounts.account(id: draft.accountID),
            category: categories.category(id: draft.categoryID),
            baseCurrency: accounts.baseCurrency)
        {
            dismiss()
        }
    }

    private var account: Account? { accounts.account(id: draft.accountID) }

    /// The amount big in the display font, then who or where under it.
    private var amountCard: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            Text("Importo").typeStyle(.label)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                TextField("0,00", text: $draft.amount)
                    #if os(iOS)
                        .keyboardType(.decimalPad)
                    #endif
                    .textFieldStyle(.plain)
                Text(AmountField.symbol(of: account?.currency ?? accounts.baseCurrency))
                    .foregroundStyle(Palette.muted)
            }
            .font(AppFont.display(40).monospacedDigit())
            .foregroundStyle(Palette.ink)
            TextField("Dove / chi (es. Bar Sport)", text: $draft.counterparty)
                .font(AppFont.text(15))
                .inputField(height: 44)
        }
        .card()
    }

    /// The day and the account, as rows with a chip on the right.
    private var whenAndWhere: some View {
        VStack(spacing: 0) {
            KeyValueRow("Data", divider: false) {
                Button {
                    pickingDay = true
                } label: {
                    Chip(title: QuickAddView.dayTitle(draft.day), systemImage: "calendar")
                }
                .buttonStyle(.plain)
            }
            KeyValueRow("Conto") {
                Menu {
                    ForEach(accounts.active) { account in
                        Button(account.displayName) { draft.accountID = account.id }
                    }
                } label: {
                    Chip(
                        title: account?.displayName ?? "Scegli",
                        systemImage: account?.type.look.symbol ?? "chevron.down")
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, Spacing.regular)
        .padding(.vertical, Spacing.tight)
        .card(padding: 0)
    }

    /// An expense on cash I don't follow would count the withdrawal twice: the summary skips it.
    private var isSkippedBySummary: Bool {
        (draft.kind == .expense || draft.kind == nil)
            && accounts.account(id: draft.accountID)?.isUntrackedCash == true
    }

    @ViewBuilder private var whatItIs: some View {
        if draft.pieces > 1 {
            Text("Diviso in \(draft.pieces) parti: si cambiano dal movimento.")
                .typeStyle(.body)
                .foregroundStyle(Palette.muted)
                .card()
        } else {
            VStack(spacing: 0) {
                KeyValueRow("Natura", divider: false) {
                    Menu {
                        ForEach(SplitKind?.choices, id: \.self) { kind in
                            Button(kind.label) { draft.kind = kind }
                        }
                    } label: {
                        Chip(title: draft.kind.label, systemImage: "chevron.down")
                    }
                    .buttonStyle(.plain)
                }
                if let categoryKind = draft.kind?.categoryKind {
                    Divider().overlay(Palette.hairline)
                    categoryRow(categoryKind)
                }
            }
            .padding(.horizontal, Spacing.regular)
            .padding(.vertical, Spacing.tight)
            .card(padding: 0)
            if isSkippedBySummary {
                Banner(
                    tone: .attention, title: "Non segui i contanti:",
                    text: "questa spesa non conta nel Riepilogo, perché il prelievo conta già "
                        + "come speso.")
            }
        }
    }

    /// The category with its badge; it opens the picker.
    private func categoryRow(_ kind: CategoryKind) -> some View {
        let category = categories.category(id: draft.categoryID)
        return NavigationLink {
            CategoryPicker(categories: categories, kind: kind, selected: draft.categoryID) {
                category, _ in
                draft.categoryID = category?.id
            }
        } label: {
            HStack(spacing: Spacing.medium) {
                CategoryBadge(
                    look: categories.look(of: draft.categoryID) ?? .unclassified, size: .small)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Categoria").typeStyle(.caption)
                    Text(category?.displayName ?? "Nessuna").typeStyle(.strong)
                }
                Spacer()
                Chevron()
            }
            .rowPadding()
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private var dayPicker: some View {
        NavigationStack {
            DatePicker("Data", selection: $draft.day, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .tint(Palette.accentCalendar)
                .padding(Spacing.screen)
                .navigationTitle("Quando?")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Fatto") { pickingDay = false }
                    }
                }
        }
        .presentationDetents([.medium])
    }
}
