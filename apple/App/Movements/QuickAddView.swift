import SpiccioliCore
import SwiftUI

/// "Spesa rapida", the + of Movimenti: a cash expense in three taps. The keypad is open at
/// once: type the amount, tap a recent category, save. The account starts on Contanti, the one
/// that never arrives on its own. "Più dettagli" hands what I typed to the full form.
struct QuickAddView: View {
    let movements: MovementsModel
    let accounts: AccountsModel
    let categories: CategoriesModel
    /// Opens the full form with what I typed so far.
    let onMoreDetails: (TypedDraft) -> Void

    @State private var draft: TypedDraft
    @State private var input = AmountInput()
    @State private var naming = false
    @State private var name = ""
    @State private var pickingDay = false
    @State private var pickingCategory = false
    @Environment(\.dismiss) private var dismiss
    @Environment(ToastCenter.self) private var toasts

    init(
        movements: MovementsModel, accounts: AccountsModel, categories: CategoriesModel,
        onMoreDetails: @escaping (TypedDraft) -> Void
    ) {
        self.movements = movements
        self.accounts = accounts
        self.categories = categories
        self.onMoreDetails = onMoreDetails
        _draft = State(initialValue: .newExpense(accounts: accounts.active))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            header
            amount
            if let message = movements.message {
                Banner(problem: message)
            }
            Text("Pagato con").typeStyle(.label)
            accountChips
            Text("Categoria").typeStyle(.label)
            categoryChips
            Spacer(minLength: 0)
            Keypad(input: $input)
            Button(draft.isOutflow ? "Salva spesa" : "Salva entrata", action: save)
                .buttonStyle(.primary(.regular, fullWidth: true))
                .disabled(input.decimal == 0 || account == nil)
            Button("Più dettagli") { onMoreDetails(fullDraft) }
                .font(AppFont.text(14, weight: .bold))
                .foregroundStyle(Palette.accentText)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, Spacing.screen)
        .padding(.top, Spacing.large)
        .padding(.bottom, Spacing.small)
        .background(Palette.background)
        .onChange(of: draft.isOutflow) { _, isOutflow in
            draft.kind = isOutflow ? .expense : .income
            draft.categoryID = nil
        }
        .alert("Dove?", isPresented: $naming) {
            TextField("Bar Sport", text: $name)
            Button("OK") { draft.counterparty = name.trimmingCharacters(in: .whitespaces) }
            Button("Annulla", role: .cancel) {}
        }
        .sheet(isPresented: $pickingDay) { dayPicker }
        .sheet(isPresented: $pickingCategory) {
            NavigationStack {
                CategoryPicker(
                    categories: categories, kind: categoryKind, selected: draft.categoryID
                ) { category, _ in draft.categoryID = category?.id }
            }
        }
        #if os(iOS)
            .presentationDragIndicator(.visible)
        #endif
        .presentationBackground(Palette.background)
    }

    // MARK: Pieces

    /// Uscita / Entrata and ✕.
    private var header: some View {
        HStack {
            PillSegmented(selection: $draft.isOutflow, options: [true, false]) {
                $0 ? "Uscita" : "Entrata"
            }
            .frame(width: 200)
            Spacer()
            Button("Chiudi", systemImage: "xmark") { dismiss() }
                .buttonStyle(.icon)
        }
    }

    /// The amount, big, with "Oggi" and "Dove?" under it.
    private var amount: some View {
        VStack(spacing: Spacing.small) {
            TypingAmount(input: input, currency: account?.currency ?? accounts.baseCurrency)
            Doodle.squiggle(width: 56)
            HStack(spacing: 6) {
                Button {
                    pickingDay = true
                } label: {
                    Chip(title: Self.dayTitle(draft.day), systemImage: "calendar")
                }
                Button {
                    name = draft.counterparty
                    naming = true
                } label: {
                    Chip(
                        title: draft.counterparty.isEmpty ? "Dove?" : draft.counterparty,
                        systemImage: "pencil", style: draft.counterparty.isEmpty ? .dashed : .normal
                    )
                }
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
    }

    private var accountChips: some View {
        chipRow(accounts.quickAddAccounts) { account in
            Button {
                draft.accountID = account.id
            } label: {
                Chip(
                    title: account.displayName, systemImage: account.type.look.symbol,
                    style: account.id == draft.accountID ? .selected : .normal)
            }
        }
    }

    /// The last categories I typed, the chosen one too if it came from "Altro…", then "Altro…".
    private var categoryChips: some View {
        let recent = RecentCategories.suggested(
            categoryKind, blocks: movements.shown, tree: categories.tree)
        let chosen = categories.category(id: draft.categoryID)
        // A chip I tap stays where it is; one picked from "Altro…" comes first.
        let shown =
            if let chosen, !recent.contains(where: { $0.id == chosen.id }) {
                [chosen] + recent
            } else {
                recent
            }
        return chipRow(Array(shown.prefix(4))) { category in
            let isChosen = category.id == draft.categoryID
            Button {
                draft.categoryID = isChosen ? nil : category.id
            } label: {
                Chip(
                    title: category.displayName,
                    systemImage: categories.look(of: category.id)?.symbol,
                    style: isChosen ? .selected : .normal)
            }
        } trailing: {
            Button {
                pickingCategory = true
            } label: {
                Chip(title: "Altro…", style: .dashed)
            }
        }
    }

    /// Chips in a row that scrolls sideways, edge to edge.
    private func chipRow<Item: Identifiable, Content: View, Trailing: View>(
        _ items: [Item], @ViewBuilder chip: @escaping (Item) -> Content,
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: Spacing.small) {
                ForEach(items) { chip($0) }
                trailing()
            }
            .buttonStyle(.plain)
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
        .padding(.horizontal, -Spacing.screen)
    }

    private var dayPicker: some View {
        NavigationStack {
            DatePicker("Data", selection: $draft.day, in: ...Date(), displayedComponents: .date)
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

    // MARK: Saving

    private var account: Account? { accounts.account(id: draft.accountID) }
    private var categoryKind: CategoryKind { draft.isOutflow ? .expense : .income }

    /// The draft with the amount typed so far, written as the full form shows it ("12,5").
    private var fullDraft: TypedDraft {
        var full = draft
        full.amount =
            input.isEmpty ? "" : input.decimal.formatted(.number.grouping(.never))
        return full
    }

    private func save() {
        var typed = draft
        typed.amount = input.canonical
        let category = categories.category(id: draft.categoryID)
        if movements.saveTyped(
            typed, account: account, category: category, baseCurrency: accounts.baseCurrency)
        {
            toasts.show(
                Self.savedLine(
                    what: category?.displayName ?? draft.counterparty, amount: input.decimal,
                    account: account))
            dismiss()
        }
    }

    /// The toast after saving: "Salvato: Bar, 12,50 € in contanti", "Salvato: 8,00 € su Fineco".
    static func savedLine(what: String, amount: Decimal, account: Account?) -> String {
        let currency = account?.currency ?? "EUR"
        var line = "Salvato: "
        if !what.isEmpty { line += "\(what), " }
        line += amount.formatted(.currency(code: currency))
        if let account {
            line += account.type == .cash ? " in contanti" : " su \(account.displayName)"
        }
        return line
    }

    /// "Oggi", "Ieri", else "24 nov".
    static func dayTitle(_ day: Date, calendar: Calendar = .current) -> String {
        if calendar.isDateInToday(day) { return "Oggi" }
        if calendar.isDateInYesterday(day) { return "Ieri" }
        return day.formatted(.dateTime.day().month(.abbreviated))
    }
}
