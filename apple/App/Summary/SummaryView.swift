import SpiccioliCore
import SwiftUI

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
        let summary = model.summary
        NavigationStack(path: $path) {
            FloorScreen(
                title: model.monthTitle, floor: .month, summary: summary.totalExpenses.shown()
            ) {
                MonthFloor(model: model)
            } sheet: {
                sheet(summary)
            } actions: {
                ToolbarItem { HideAmountsBarButton() }
                ToolbarSpacer(.fixed)
                ToolbarItemGroup {
                    Button("Mese prima", systemImage: "chevron.left") { look(at: \.previous) }
                    // The future has nothing yet: no going past this month.
                    Button("Mese dopo", systemImage: "chevron.right") { look(at: \.next) }
                        .disabled(model.isCurrentMonth)
                }
            }
            .refreshingBanks(movements)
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
            .navigationDestination(for: SpendingRoute.self) { route in
                Group {
                    switch route.part {
                    case .category(let id): CategorySpendingView(model: model, categoryID: id)
                    case .cash: CashSpendingView(model: model)
                    }
                }
                .zoomDestination(route)
            }
            .navigationDestination(for: SummaryMerchant.self) { merchant in
                MerchantPage(model: model, key: merchant.key).zoomDestination(merchant)
            }
            .navigationDestination(for: SummaryDay.self) { day in
                DayPage(model: model, day: day.day).zoomDestination(day)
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
        .zoomStack()
        // The ritual takes the whole screen on the iPhone; the Mac has no full-screen cover.
        // On the stack, not on the page inside it: from there the system closes the cover and
        // opens it again, back at the first step, as soon as the ritual shows a sheet of its own.
        #if os(iOS)
            .fullScreenCover(isPresented: $reviewingWeek) { weekReviewView }
        #else
            .sheet(isPresented: $reviewingWeek) { weekReviewView }
        #endif
    }

    private func look(at month: KeyPath<CalendarMonth, CalendarMonth>) {
        withAnimation(.snappy) { model.month = model.month[keyPath: month] }
    }

    /// The month's figures, then the cards I chose, each a stretch of the sheet.
    private func sheet(_ summary: SpendingSummary) -> some View {
        let isMonthEmpty = isEmpty(summary)
        return VStack(alignment: .leading, spacing: 28) {
            SyncNoticesView(notices: movements.syncNotices, showBanks: showBanks)
            if isMonthEmpty {
                EmptyState(
                    title: "Niente a \(model.monthName)",
                    text: "Qui vedi quanto spendi e dove, mese per mese.", mood: .sleepy)
            } else {
                MonthFigures(summary: summary)
            }
            ForEach(home.layout.cards) { card in
                if !(isMonthEmpty && card.isAboutTheMonth) { view(of: card) }
            }
            Button("Modifica Home", systemImage: "square.grid.2x2") { editingHome = true }
                .buttonStyle(.dashed)
        }
        .buttonStyle(.plain)  // links keep their own colours, not the tint
    }

    @ViewBuilder
    private func view(of card: HomeCard) -> some View {
        switch card {
        case .mosaic:
            MosaicCard(model: model)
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
            WhereItWentCard(model: model)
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

    /// Nothing happened in the month: no spending, no income, nothing to classify.
    private func isEmpty(_ summary: SpendingSummary) -> Bool {
        movements.hasLoaded && summary.expenses.isEmpty && summary.cash.amount == 0
            && summary.totalIncome.amount == 0 && summary.unclassifiedMovements == 0
    }

    private var weekReviewView: some View {
        WeekReviewView(
            model: weekReview, movements: movements, categories: categories, rules: rules,
            accounts: accounts, imports: imports)
    }
}
