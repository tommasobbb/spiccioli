import SpiccioliCore
import SwiftUI

/// Movimenti: every movement, grouped by day with the day's total, newest first. A search field
/// and one chip per account narrow the list (`MovementList` in the Core does the filtering).
struct MovementsView: View {
    let model: MovementsModel
    @Environment(ToastCenter.self) private var toasts
    let categories: CategoriesModel
    let rules: RulesModel
    let accounts: AccountsModel
    /// The account chip chosen; nil = "Tutti". Kept by the app: an account's detail opens
    /// Movimenti on that account.
    @Binding var account: UUID?
    /// "Rinnova" on an expired bank permission opens Banche.
    let showBanks: () -> Void
    /// Opens Spesa rapida, kept by the app: its "Più dettagli" opens the full form after it.
    let quickAdd: () -> Void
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
                    SearchField(prompt: "Cerca negozi e importi", text: $search)
                    if accounts.active.count > 1 { accountChips }
                    SyncNoticesView(
                        notices: model.syncNotices.filter { !$0.isHeadsUp },
                        isRefreshing: model.isRefreshing, showBanks: showBanks)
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
            .refreshingBanks(model)
            .navigationTitle("Movimenti")  // the back button's menu and the Mac's window
            #if os(iOS)
                // The title is in the page, as in the mockup: no bar on the root.
                .toolbar(.hidden, for: .navigationBar)
            #endif
            .toolbar {
                // The Mac has no pull to refresh.
                Button("Aggiorna", systemImage: "arrow.clockwise") {
                    Task {
                        if let toast = SyncNoticesView.toast(for: await model.refresh()) {
                            toasts.show(toast)
                        }
                    }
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
                .overlay(alignment: .topTrailing) {
                    // A small coin tossed next to the title.
                    Doodle.coin(size: 20).rotationEffect(.degrees(14)).offset(x: 24, y: -2)
                        .accessibilityHidden(true)
                }
            Spacer()
            Button("Nuovo movimento", systemImage: "plus", action: add)
                .buttonStyle(.icon)
        }
        .padding(.top, Spacing.tight)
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

    /// "Oggi  mer 26 nov" with the day's total on the right, muted: the day leads.
    private func dayHeader(_ day: MovementList.Day) -> some View {
        let (name, date) = Self.titleParts(of: day.date)
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(name)
                .font(AppFont.display(17, relativeTo: .headline))
                .foregroundStyle(Palette.ink)
            if let date { Text(date).typeStyle(.caption) }
            Spacer()
            Text(day.total.shown(signed: true))
                .font(AppFont.text(13, weight: .bold, relativeTo: .caption))
                .monospacedDigit()
                .foregroundStyle(Palette.muted)
        }
        .padding(.horizontal, 2)
        .padding(.top, Spacing.small)
        .padding(.bottom, -4)
    }

    /// ("Oggi", "mer 26 nov"), ("Ieri", "mar 25 nov"), ("lun 24 nov", nil).
    static func titleParts(of day: CalendarDay) -> (String, String?) {
        let date = day.startOfDay().formatted(
            .dateTime.weekday(.abbreviated).day().month(.abbreviated))
        let today = CalendarDay(Date())
        if day == today { return ("Oggi", date) }
        if day == today.adding(days: -1) { return ("Ieri", date) }
        return (date, nil)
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

    /// The +: Spesa rapida on the iPhone, the full form on the Mac (as ⌘N).
    private func add() {
        #if os(iOS)
            quickAdd()
        #else
            newMovement()
        #endif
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
