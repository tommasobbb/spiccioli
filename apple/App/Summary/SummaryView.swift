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
    let home: HomeLayoutModel
    /// "Da classificare" opens the Inbox tab.
    let showInbox: () -> Void
    /// "Rinnova" on an expired bank permission opens Banche.
    let showBanks: () -> Void
    @State private var reviewingWeek = false
    /// The trip whose new event is being named; then its detail opens.
    @State private var creatingTrip: TripProposal?
    @State private var path = NavigationPath()
    @State private var editingHome = false

    var body: some View {
        let isMonthEmpty = isEmpty(model.summary)
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    SyncNoticesView(
                        notices: movements.syncNotices, isRefreshing: movements.isRefreshing,
                        showBanks: showBanks)
                    ForEach(home.layout.cards) { card in
                        view(of: card, isMonthEmpty: isMonthEmpty)
                    }
                    Button("Modifica Home", systemImage: "square.grid.2x2") {
                        editingHome = true
                    }
                    .buttonStyle(.dashed)
                    .padding(.top, Spacing.small)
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
            .sheet(isPresented: $editingHome) {
                NavigationStack { HomeEditorView(model: home, categories: categories) }
            }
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
            .navigationDestination(for: SummaryMerchant.self) { merchant in
                MerchantPage(model: model, key: merchant.key)
            }
            .navigationDestination(for: SummaryDay.self) { day in
                DayPage(model: model, day: day.day)
            }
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

    @ViewBuilder
    private func view(of card: HomeCard, isMonthEmpty: Bool) -> some View {
        if isMonthEmpty && card.isAboutTheMonth {
            // Once, in place of the first of the month's cards.
            if card == home.layout.cards.first(where: \.isAboutTheMonth) {
                EmptyState(
                    title: "Niente a \(model.monthName)",
                    text: "Qui vedi quanto spendi e dove, mese per mese.", mood: .sleepy
                )
                .card()
            }
        } else {
            switch card {
            case .spent:
                SpentCard(model: model)
            case .weekReview:
                WeekReviewCard(
                    weekName: weekReview.weekName, pendingCount: weekReview.pendingCount,
                    isProminent: weekReview.isProminent, isClosed: weekReview.isClosed
                ) { reviewingWeek = true }
            case .shortcuts:
                ShortcutsCard(movements: movements, events: events, showInbox: showInbox)
            case .trips:
                ForEach(events.trips) { trip in
                    TripSuggestionCard(trip: trip) {
                        creatingTrip = trip
                    } onDismiss: {
                        events.dismissTrip(trip)
                    }
                }
            case .whereItWent:
                WhereItWentCard(model: model, categories: categories)
            case .pace:
                PaceCard(model: model)
            case .calendar:
                CalendarCard(model: model)
            case .largest:
                LargestCard(model: model)
            case .merchants:
                MerchantsCard(model: model)
            case .monthTrend(let months):
                MonthTrendCard(model: model, months: months)
            case .incomeAndSpending(let months):
                IncomeAndSpendingCard(model: model, months: months)
            case .category(let id):
                CategoryCard(model: model, categoryID: id)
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
}
