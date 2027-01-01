import SpiccioliCore
import SwiftUI

/// A movement as the page that opens from its row in Movimenti. Its own type, so only that page
/// zooms: one opened from inside the detail (an UUID) is pushed as usual.
struct ListedMovementRoute: Hashable {
    let movementID: UUID
}

/// Movimenti: every movement on one sheet, by day with the day's total, newest first. The
/// system's search and the accounts on the upper floor narrow the list (`MovementList` in the
/// Core does the filtering).
struct MovementsView: View {
    let model: MovementsModel
    @Environment(ToastCenter.self) private var toasts
    let categories: CategoriesModel
    let rules: RulesModel
    let accounts: AccountsModel
    /// The account chosen; nil = "Tutti". Kept by the app: an account's detail opens
    /// Movimenti on that account.
    @Binding var account: UUID?
    /// "Rinnova" on an expired bank permission opens Banche.
    let showBanks: () -> Void
    /// Opens Spesa rapida, kept by the app: its "Più dettagli" opens the full form after it.
    let quickAdd: () -> Void
    @State private var typing: TypedDraft?
    @State private var search = ""
    @State private var scroll = ScrollPosition(edge: .top)

    var body: some View {
        NavigationStack {
            FloorScreen(
                title: "Movimenti",
                // Once the filters are out of sight, the bar says which one is on.
                summary: account.flatMap { accounts.account(id: $0)?.displayName }
            ) {
                if accounts.active.count > 1 {
                    AccountFilter(accounts: accounts.active, selection: $account)
                }
            } sheet: {
                sheet(model.days(account: account, search: search))
            } actions: {
                #if os(macOS)
                    // The Mac has no pull to refresh.
                    ToolbarItem {
                        Button("Aggiorna", systemImage: "arrow.clockwise", action: refresh)
                            .keyboardShortcut("r")
                    }
                    ToolbarItem {
                        Button("Nuovo movimento", systemImage: "plus", action: newMovement)
                            .keyboardShortcut("n")
                    }
                #else
                    ToolbarItem {
                        Button("Nuovo movimento", systemImage: "plus", action: quickAdd)
                            .buttonStyle(.glassProminent)
                            .tint(Palette.accent)
                    }
                #endif
            }
            .searchable(
                text: $search, placement: Self.searchPlacement,
                prompt: "Cerca un nome o un importo"
            )
            .autocorrectionDisabled()
            .scrollDismissesKeyboard(.immediately)
            .scrollPosition($scroll)
            // The search stays in sight far down the list, and Tu picks an account from outside:
            // either way the newest of what is left comes first.
            .onChange(of: search) { scroll.scrollTo(edge: .top) }
            .onChange(of: account) { scroll.scrollTo(edge: .top) }
            .refreshingBanks(model)
            .navigationDestination(for: ListedMovementRoute.self) { route in
                detail(of: route.movementID).zoomDestination(route)
            }
            .navigationDestination(for: UUID.self) { detail(of: $0) }
            .sheet(item: $typing) { draft in
                NavigationStack {
                    TypedMovementView(
                        model: model, accounts: accounts, categories: categories, draft: draft)
                }
            }
        }
        .zoomStack()
    }

    /// Under the title, always in sight; on the Mac in the window's toolbar.
    private static var searchPlacement: SearchFieldPlacement {
        #if os(iOS)
            .navigationBarDrawer(displayMode: .always)
        #else
            .toolbar
        #endif
    }

    private func detail(of id: UUID) -> some View {
        MovementDetailView(
            model: model, categories: categories, rules: rules, accounts: accounts, id: id)
    }

    // MARK: Sheet

    /// Lazy: a day is built only when it scrolls into view, like a Python generator that yields
    /// rows on demand. Years of movements stay smooth.
    private func sheet(_ days: [MovementList.Day]) -> some View {
        LazyVStack(alignment: .leading, spacing: Spacing.large) {
            SyncNoticesView(
                notices: model.syncNotices.filter { !$0.isHeadsUp }, showBanks: showBanks)
            if let message = model.message {
                Banner(problem: message)
            }
            if model.hasLoaded && model.shown.isEmpty && model.message == nil {
                EmptyState(
                    title: "Nessun movimento",
                    text: model.blocks.isEmpty
                        ? "Collega una banca da Tu → Banche, o segna una spesa con +."
                        : "Ancora nessun movimento da quando tieni traccia."
                )
                .padding(.top, 60)
            } else if days.isEmpty && model.hasLoaded {
                Text("Nessun movimento trovato.")
                    .typeFont(.body)
                    .foregroundStyle(Palette.muted)
                    .frame(maxWidth: .infinity)
                    .padding(.top, Spacing.large)
            }
            ForEach(days) { day in
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    dayHeader(day)
                    DividedRows {
                        ForEach(day.blocks) { row($0) }
                    }
                }
            }
            if let hidden = model.hiddenNote {
                Text(hidden).typeStyle(.caption).frame(maxWidth: .infinity)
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
    }

    /// "Oggi  mer 26 nov" with the day's total on the right, muted: the day leads.
    private func dayHeader(_ day: MovementList.Day) -> some View {
        let (name, date) = Self.titleParts(of: day.date)
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(name).typeStyle(.cardTitle)
            if let date { Text(date).typeStyle(.caption) }
            Spacer()
            Text(day.total.shown(signed: true)).typeStyle(.caption).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func row(_ block: MovementBlock) -> some View {
        let route = ListedMovementRoute(movementID: block.id)
        return NavigationLink(value: route) {
            MovementRow(block: block, categories: categories, accounts: accounts)
        }
        .buttonStyle(.row)
        .zoomSource(route)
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

    #if os(macOS)
        private func refresh() {
            Task {
                if let toast = SyncNoticesView.toast(for: await model.refresh()) {
                    toasts.show(toast)
                }
            }
        }

        private func newMovement() {
            typing = .newExpense(accounts: accounts.active)
        }
    #endif
}

/// "Tutti" and the accounts in use, as words in a row that scrolls to the screen's edges: the
/// one chosen in ink with a line under it.
private struct AccountFilter: View {
    let accounts: [Account]
    @Binding var selection: UUID?
    @Namespace private var namespace

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 20) {
                    option("Tutti", id: nil)
                    ForEach(accounts) { option($0.displayName, id: $0.id) }
                }
            }
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, Spacing.screen, for: .scrollContent)
            // Chosen from Tu, an account may be past the edge: bring it in sight.
            .onChange(of: selection, initial: true) { _, chosen in
                withAnimation(.snappy) { proxy.scrollTo(chosen, anchor: .center) }
            }
        }
        .padding(.horizontal, -Spacing.screen)
        .padding(.bottom, -Spacing.medium)
    }

    private func option(_ title: String, id: UUID?) -> some View {
        let isChosen = selection == id
        return Button {
            withAnimation(.snappy) { selection = id }
        } label: {
            Text(title).typeFont(.strong)
                .foregroundStyle(isChosen ? .primary : .secondary)
                .padding(.vertical, 10)
                .overlay(alignment: .bottom) {
                    if isChosen {
                        // One line that slides from word to word, not two that fade.
                        Capsule().frame(height: 3)
                            .matchedGeometryEffect(id: "line", in: namespace)
                    }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .id(id)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

extension Movement {
    /// The movement's name (Core `name`), else what it is: "Spesa", "Entrata". Rows that know
    /// the category use it instead (`MovementRow`).
    var displayTitle: String { name ?? (amount.amount < 0 ? "Spesa" : "Entrata") }
}
