import SpiccioliCore
import SwiftUI

/// Movimenti: every movement, grouped by day with the day's total, newest first. A search field
/// and one chip per account narrow the list (`MovementList` in the Core does the filtering).
struct MovementsView: View {
    let model: MovementsModel
    let categories: CategoriesModel
    let rules: RulesModel
    let accounts: AccountsModel
    /// The account chip chosen; nil = "Tutti". Kept by the app: an account's detail opens
    /// Movimenti on that account.
    @Binding var account: UUID?
    /// "Rinnova" on an expired bank permission opens Banche.
    let showBanks: () -> Void
    @State private var typing: TypedDraft?
    @State private var search = ""

    var body: some View {
        let days = model.days(account: account, search: search)
        NavigationStack {
            ScrollView {
                // Lazy: a day's card is built only when it scrolls into view, like a Python
                // generator that yields rows on demand. Years of movements stay smooth.
                LazyVStack(alignment: .leading, spacing: 14) {
                    header
                    searchField
                    if accounts.active.count > 1 { accountChips }
                    SyncNoticesView(notices: model.syncNotices, showBanks: showBanks)
                    if let message = model.message {
                        Banner(problem: message)
                    }
                    if model.hasLoaded && model.shown.isEmpty && model.message == nil {
                        EmptyState(
                            title: "Nessun movimento",
                            text: model.blocks.isEmpty
                                ? "Collega una banca da Tu → Banche, o segna una spesa con +."
                                : "Ancora nessun movimento da quando tieni traccia.")
                    } else if days.isEmpty && model.hasLoaded {
                        Text("Nessun movimento trovato.")
                            .typeStyle(.body)
                            .foregroundStyle(Palette.muted)
                            .frame(maxWidth: .infinity)
                            .padding(.top, Spacing.large)
                    }
                    ForEach(days) { day in
                        dayHeader(day)
                        dayCard(day)
                    }
                    if let hidden = model.hiddenNote {
                        Text(hidden)
                            .typeStyle(.caption)
                            .foregroundStyle(Palette.muted)
                            .frame(maxWidth: .infinity)
                    }
                    if model.pendingEdits > 0 {
                        Text(
                            model.pendingEdits == 1
                                ? "1 modifica da inviare"
                                : "\(model.pendingEdits) modifiche da inviare"
                        )
                        .typeStyle(.caption)
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.small)
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Palette.background)
            .refreshable { await model.refresh() }
            .navigationTitle("Movimenti")  // the back button's menu and the Mac's window
            #if os(iOS)
                // The title is in the page, as in the mockup: no bar on the root.
                .toolbar(.hidden, for: .navigationBar)
            #endif
            .toolbar {
                // The Mac has no pull to refresh.
                Button("Aggiorna", systemImage: "arrow.clockwise") {
                    Task { await model.refresh() }
                }
                .keyboardShortcut("r")
                #if os(macOS)
                    Button("Nuovo movimento", systemImage: "plus", action: newMovement)
                        .keyboardShortcut("n")
                #endif
            }
            .navigationDestination(for: UUID.self) { id in
                MovementDetailView(
                    model: model, categories: categories, rules: rules, accounts: accounts, id: id)
            }
            .sheet(item: $typing) { draft in
                NavigationStack {
                    TypedMovementView(
                        model: model, accounts: accounts, categories: categories, draft: draft)
                }
            }
        }
    }

    private var header: some View {
        HStack {
            Text("Movimenti").typeStyle(.title)
            Spacer()
            Button("Nuovo movimento", systemImage: "plus", action: newMovement)
                .buttonStyle(.icon)
        }
        .padding(.top, Spacing.tight)
    }

    /// A field of our own, not `.searchable`: the system one lives in the navigation bar,
    /// which this screen hides to keep the big title in the page.
    private var searchField: some View {
        HStack(spacing: Spacing.small) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Palette.muted)
            TextField("Cerca negozi, note, importi", text: $search)
                .font(AppFont.text(16, weight: .medium))
                .foregroundStyle(Palette.ink)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !search.isEmpty {
                Button("Cancella", systemImage: "xmark.circle.fill") { search = "" }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(Palette.muted)
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
        .background(Palette.surface, in: .rect(cornerRadius: Radius.small))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.small).strokeBorder(Palette.hairline)
        }
    }

    /// "Tutti" and one chip per account in use, in a row that scrolls to the screen's edges.
    private var accountChips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Spacing.small) {
                chip("Tutti", id: nil)
                ForEach(accounts.active) { chip($0.displayName, id: $0.id) }
            }
        }
        .scrollIndicators(.hidden)
        .contentMargins(.horizontal, Spacing.screen, for: .scrollContent)
        .padding(.horizontal, -Spacing.screen)
    }

    private func chip(_ title: String, id: UUID?) -> some View {
        Button {
            withAnimation(.snappy) { account = id }
        } label: {
            Chip(title: title, style: account == id ? .selected : .normal)
        }
        .buttonStyle(.plain)
    }

    /// "OGGI · MER 26 NOV" with the day's total on the right.
    private func dayHeader(_ day: MovementList.Day) -> some View {
        HStack {
            Text(Self.title(of: day.date))
            Spacer()
            Text(
                day.total.amount,
                format: .currency(code: day.total.currency).sign(strategy: .always())
            )
            .monospacedDigit()
        }
        .typeStyle(.label)
        .padding(.horizontal, 2)
        .padding(.top, Spacing.tight)
        .padding(.bottom, -6)
    }

    private func dayCard(_ day: MovementList.Day) -> some View {
        VStack(spacing: 0) {
            ForEach(day.blocks) { block in
                if block.id != day.blocks.first?.id {
                    Divider().overlay(Palette.hairline)
                }
                NavigationLink(value: block.id) {
                    MovementRow(block: block, categories: categories, accounts: accounts)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .card(padding: Spacing.regular)
    }

    /// "Oggi · mer 26 nov", "Ieri · mar 25 nov", "lun 24 nov".
    static func title(of day: CalendarDay) -> String {
        let date = day.startOfDay().formatted(
            .dateTime.weekday(.abbreviated).day().month(.abbreviated))
        let today = CalendarDay(Date())
        if day == today { return "Oggi · \(date)" }
        if day == today.adding(days: -1) { return "Ieri · \(date)" }
        return date
    }

    private func newMovement() {
        typing = .newExpense(accounts: accounts.active)
    }
}

extension Movement {
    /// The movement's name (Core `name`), else what it is: "Spesa", "Entrata". Rows that know
    /// the category use it instead (`MovementRow`).
    var displayTitle: String { name ?? (amount.amount < 0 ? "Spesa" : "Entrata") }
}
