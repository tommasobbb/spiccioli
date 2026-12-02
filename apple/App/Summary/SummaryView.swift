import Charts
import SpiccioliCore
import SwiftUI

/// A line of the summary to open: a category, or the spending with no category (nil).
struct SummaryCategory: Hashable {
    let categoryID: UUID?
}

/// The "Contanti" line to open: withdrawals into cash I don't follow.
struct SummaryCash: Hashable {}

/// The "Eventi" row to open: trips and projects.
struct SummaryEvents: Hashable {}

/// The month's spending counts my share of each expense: a 100 € dinner for four is 25 €, and
/// the 75 € that come back for it are not negative spending in their month (Core `Summary`).
struct SummaryView: View {
    @Bindable var model: SummaryModel
    let movements: MovementsModel
    let categories: CategoriesModel
    let rules: RulesModel
    let accounts: AccountsModel
    let weekReview: WeekReviewModel
    let imports: SatispayImports
    let events: EventsModel
    /// "Da classificare" opens the Inbox tab.
    let showInbox: () -> Void
    /// "Rinnova" on an expired bank permission opens Banche.
    let showBanks: () -> Void
    @State private var reviewingWeek = false
    /// The trip whose new event is being named; then its detail opens.
    @State private var creatingTrip: TripProposal?
    @State private var path = NavigationPath()

    /// "Tutte": every category in "Dove sono andati", not only the five largest.
    @State private var showingAllCategories = false

    var body: some View {
        let summary = model.summary
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    SyncNoticesView(
                        notices: movements.syncNotices, isRefreshing: movements.isRefreshing,
                        showBanks: showBanks)
                    if isEmpty(summary) {
                        EmptyState(
                            title: "Niente a \(model.monthName)",
                            text: "Qui vedi quanto spendi e dove, mese per mese.", mood: .sleepy
                        )
                        .card()
                    } else {
                        hero(summary)
                    }
                    WeekReviewCard(
                        weekName: weekReview.weekName, pendingCount: weekReview.pendingCount,
                        isProminent: weekReview.isProminent, isClosed: weekReview.isClosed
                    ) { reviewingWeek = true }
                    tiles
                    ForEach(events.trips) { trip in
                        TripSuggestionCard(trip: trip) {
                            creatingTrip = trip
                        } onDismiss: {
                            events.dismissTrip(trip)
                        }
                    }
                    if !summary.expenses.isEmpty || summary.cash.amount != 0 {
                        whereItWent(summary)
                    }
                }
                .buttonStyle(.plain)  // links keep the cards' colours, not the tint
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.small)
            }
            .background(Palette.background)
            .refreshingBanks(movements)
            .navigationTitle("Home")  // the back button's menu and the Mac's window
            #if os(iOS)
                // The title is in the page, as in the mockup: no bar on the root.
                .toolbar(.hidden, for: .navigationBar)
            #endif
            // The ritual takes the whole screen on the iPhone; the Mac has no full-screen cover.
            #if os(iOS)
                .fullScreenCover(isPresented: $reviewingWeek) { weekReviewView }
            #else
                .sheet(isPresented: $reviewingWeek) { weekReviewView }
            #endif
            .sheet(item: $creatingTrip) { trip in
                NavigationStack {
                    EventFormView(
                        title: "Nuovo evento", event: events.draftEvent(from: trip),
                        message: events.message
                    ) { name, start, end in
                        guard
                            let created = events.create(name: name, startDate: start, endDate: end)
                        else { return false }
                        path.append(EventRoute(eventID: created.id))
                        return true
                    }
                }
            }
            .navigationDestination(for: SummaryCategory.self) { line in
                CategorySpendingView(
                    model: model, categories: categories, categoryID: line.categoryID)
            }
            .navigationDestination(for: SummaryCash.self) { _ in CashSpendingView(model: model) }
            .navigationDestination(for: SummaryEvents.self) { _ in EventsView(model: events) }
            .navigationDestination(for: EventRoute.self) { route in
                EventDetailView(model: events, eventID: route.eventID)
            }
            .navigationDestination(for: UUID.self) { id in
                MovementDetailView(
                    model: movements, categories: categories, rules: rules, accounts: accounts,
                    id: id)
            }
        }
    }

    /// Nothing happened in the month: no spending, no income, nothing to classify.
    private func isEmpty(_ summary: SpendingSummary) -> Bool {
        movements.hasLoaded && summary.expenses.isEmpty && summary.cash.amount == 0
            && summary.totalIncome.amount == 0 && summary.unclassifiedMovements == 0
    }

    // MARK: Header

    /// "Ciao! · mer 26 nov", then the month with ‹ › (no going past this month).
    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(
                "Ciao! · \(Date().formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))"
            )
            .typeStyle(.label)
            HStack(spacing: 6) {
                Text(model.monthTitle).typeStyle(.title)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Spacer(minLength: Spacing.small)
                Button("Mese prima", systemImage: "chevron.left") {
                    model.month = model.month.previous
                }
                .buttonStyle(.icon)
                Button("Mese dopo", systemImage: "chevron.right") {
                    model.month = model.month.next
                }
                .buttonStyle(.icon)
                .disabled(model.isCurrentMonth)
            }
        }
        .padding(.top, Spacing.tight)
    }

    private var weekReviewView: some View {
        WeekReviewView(
            model: weekReview, movements: movements, categories: categories, rules: rules,
            accounts: accounts, imports: imports)
    }

    // MARK: Hero

    /// The answer to the Home's question: how much I spent this month.
    private func hero(_ summary: SpendingSummary) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text("Speso a \(model.month.shortName)")
                    .font(AppFont.text(13, weight: .bold, relativeTo: .subheadline))
                    .opacity(0.85)
                HideAmountsButton().padding(.vertical, -14)  // tappable, without a taller line
            }
            HeroAmount(money: summary.totalExpenses)
                .padding(.top, 6).padding(.bottom, 10)
            HStack(spacing: 6) {
                if let change = model.changeFromPreviousMonth, change.amount != 0 {
                    comparison(change)
                }
                if summary.isProvisional { Pill(title: "Provvisorio", tone: .plain) }
            }
            HStack(spacing: 10) {
                heroBox("Entrate", summary.totalIncome)
                if summary.net.isNegative {
                    heroBox("Hai speso in più", -summary.net)
                } else {
                    heroBox("Ti restano", summary.net)
                }
            }
            .padding(.top, 14)
        }
        .card(.accent, padding: 20)
        .overlay(alignment: .topTrailing) {
            Doodle.sparkle(size: 30).padding(.top, 14).padding(.trailing, 18)
        }
        .overlay(alignment: .bottomTrailing) {
            // Runs off the edge: the card's corner cuts it.
            Doodle.squiggle(width: 80, color: Palette.onAccent.opacity(0.5))
                .offset(x: 22, y: -2)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .clipShape(.rect(cornerRadius: Radius.card))
        }
    }

    /// "↓ 212,40 € meno di ottobre" in lime (spending less is good news); "↑ 40,00 € più di
    /// ottobre" in white: never red.
    private func comparison(_ change: Money) -> some View {
        let less = change.isNegative
        let amount = (less ? -change : change).shown()
        let month = model.previousMonthName
        return Pill(
            title: less ? "↓ \(amount) meno di \(month)" : "↑ \(amount) più di \(month)",
            tone: less ? .positive : .plain)
    }

    private func heroBox(_ title: String, _ money: Money) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(AppFont.text(12, weight: .semibold, relativeTo: .caption))
                .opacity(0.8)
            MoneyText(money: money)
                .font(AppFont.text(17, weight: .bold, relativeTo: .headline))
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Spacing.medium)
        .padding(.vertical, 10)
        .background(Palette.onAccent.opacity(0.14), in: .rect(cornerRadius: 12))
    }

    // MARK: Tiles

    private static let grid = [
        GridItem(.flexible(), spacing: Spacing.medium), GridItem(.flexible()),
    ]

    /// What waits in the Inbox, and the events: shortcuts to what needs doing.
    private var tiles: some View {
        let questions = movements.suggestions.count
        let eventCount = events.choosable.count
        return LazyVGrid(columns: Self.grid, spacing: Spacing.medium) {
            Button(action: showInbox) {
                tile(
                    movements.inboxCount, "da classificare",
                    detail: questions == 0
                        ? (movements.inboxCount == 0 ? "Tutto in ordine" : "Nessuna domanda")
                        : questions == 1 ? "1 domanda per te" : "\(questions) domande per te")
            }
            NavigationLink(value: SummaryEvents()) {
                tile(
                    eventCount, eventCount == 1 ? "evento" : "eventi",
                    detail: ongoingEvent.map { "\($0.name) in corso" } ?? "Nessuno in corso")
            }
        }
    }

    /// An event whose days include today (one with no end is still going).
    private var ongoingEvent: Event? {
        let today = CalendarDay(Date())
        return events.choosable.first { event in
            guard let start = event.startDate else { return false }
            return start <= today && today <= (event.endDate ?? today)
        }
    }

    private func tile(_ count: Int, _ label: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(count, format: .number)
                .font(AppFont.display(34, relativeTo: .largeTitle))
                .tracking(-1)
                .monospacedDigit()
            Text(label).font(AppFont.text(13.5, weight: .bold, relativeTo: .subheadline))
            Text(detail).typeStyle(.caption).lineLimit(1)
        }
        .card()
    }

    // MARK: Dove sono andati

    private func whereItWent(_ summary: SpendingSummary) -> some View {
        let expenses = summary.expenses
        let shown = showingAllCategories ? expenses : Array(expenses.prefix(Self.categoriesShown))
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Dove sono andati").typeStyle(.section)
                Spacer()
                if expenses.count > Self.categoriesShown {
                    Button(showingAllCategories ? "Meno" : "Tutte") {
                        withAnimation(.snappy) { showingAllCategories.toggle() }
                    }
                    .font(AppFont.text(14, weight: .bold, relativeTo: .subheadline))
                    .foregroundStyle(Palette.accentText)
                }
            }
            .padding(.top, 10)
            VStack(spacing: 0) {
                CategoryBar(segments: segments(of: summary))
                    .padding(.bottom, Spacing.small)
                ForEach(shown) { total in
                    Divider().overlay(Palette.hairline)
                    NavigationLink(value: SummaryCategory(categoryID: total.categoryID)) {
                        LegendRow(
                            color: color(of: total.categoryID),
                            title: model.name(of: total.categoryID), amount: total.amount)
                    }
                }
                if summary.cash.amount != 0 {
                    Divider().overlay(Palette.hairline)
                    NavigationLink(value: SummaryCash()) {
                        LegendRow(color: Self.cashColor, title: "Contanti", amount: summary.cash)
                    }
                }
            }
            .card()
        }
    }

    private static let categoriesShown = 5
    /// Cash withdrawn and not followed: butter, as the "Contanti" badge in the mockup.
    private static let cashColor = CategoryPastel.butter.color

    /// One stretch per category (all of them, also those the legend hides), then cash.
    private func segments(of summary: SpendingSummary) -> [CategorySegment] {
        var segments = summary.expenses.map { total in
            CategorySegment(
                id: total.categoryID, color: color(of: total.categoryID),
                value: total.amount.amount)
        }
        if summary.cash.amount > 0 {
            segments.append(
                CategorySegment(id: "cash", color: Self.cashColor, value: summary.cash.amount))
        }
        return segments
    }

    private func color(of categoryID: UUID?) -> Color {
        (categories.look(of: categoryID) ?? .unclassified).color
    }
}

/// One horizontal bar per category, largest on top.
struct SpendingChart: View {
    let totals: [CategoryTotal]
    let name: (UUID?) -> String

    var body: some View {
        Chart(totals) { total in
            // Only the bar's length: money is a Decimal everywhere else.
            BarMark(
                x: .value("Speso", NSDecimalNumber(decimal: total.amount.amount).doubleValue),
                y: .value("Categoria", name(total.categoryID)))
        }
        .chartXAxis(.hidden)
        .frame(height: CGFloat(totals.count) * 28 + 8)
    }
}
