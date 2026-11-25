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
    @State private var reviewingWeek = false
    /// The trip whose new event is being named; then its detail opens.
    @State private var creatingTrip: TripProposal?
    @State private var path = NavigationPath()

    var body: some View {
        let summary = model.summary
        NavigationStack(path: $path) {
            List {
                Section {
                    WeekReviewCard(model: weekReview) { reviewingWeek = true }
                }
                if !events.trips.isEmpty {
                    Section {
                        ForEach(events.trips) { trip in
                            TripSuggestionCard(trip: trip) {
                                creatingTrip = trip
                            } onDismiss: {
                                events.dismissTrip(trip)
                            }
                        }
                    }
                }
                Section {
                    NavigationLink(value: SummaryEvents()) {
                        LabeledContent {
                            Text(events.choosable.count, format: .number)
                        } label: {
                            Label("Eventi", systemImage: "suitcase")
                        }
                    }
                }
                Section {
                    monthPicker
                    LabeledContent("Spese") { MoneyText(money: summary.totalExpenses) }
                    LabeledContent("Entrate") { MoneyText(money: summary.totalIncome) }
                    LabeledContent("Differenza") { MoneyText(money: summary.net) }
                        .fontWeight(.semibold)
                } footer: {
                    if summary.isProvisional {
                        Label(
                            "Mese provvisorio: per una spesa pagata anche per altri non so "
                                + "ancora quanto torna.",
                            systemImage: "hourglass"
                        )
                        .foregroundStyle(.orange)
                    }
                }
                if summary.unclassifiedMovements > 0 {
                    Section {
                        Button(action: showInbox) {
                            LabeledContent {
                                MoneyText(money: summary.unclassified)
                            } label: {
                                Text("Da classificare")
                                Text(
                                    summary.unclassifiedMovements == 1
                                        ? "1 movimento"
                                        : "\(summary.unclassifiedMovements) movimenti")
                            }
                        }
                    }
                }
                if !summary.expenses.isEmpty || summary.cash.amount != 0 {
                    Section("Per categoria") {
                        if !summary.expenses.isEmpty {
                            SpendingChart(totals: summary.expenses, name: model.name(of:))
                        }
                        if summary.cash.amount != 0 {
                            NavigationLink(value: SummaryCash()) {
                                LabeledContent("Contanti") { MoneyText(money: summary.cash) }
                            }
                        }
                        ForEach(summary.expenses) { total in
                            NavigationLink(value: SummaryCategory(categoryID: total.categoryID)) {
                                LabeledContent(model.name(of: total.categoryID)) {
                                    MoneyText(money: total.amount)
                                }
                            }
                        }
                    }
                }
            }
            .overlay {
                if movements.hasLoaded && summary.expenses.isEmpty && summary.cash.amount == 0
                    && summary.totalIncome.amount == 0
                    && summary.unclassifiedMovements == 0
                {
                    ContentUnavailableView(
                        "Niente in \(model.monthName)", systemImage: "chart.bar",
                        description: Text("Qui vedi dove vanno i soldi, mese per mese."))
                }
            }
            .navigationTitle("Riepilogo")
            .sheet(isPresented: $reviewingWeek) {
                WeekReviewView(
                    model: weekReview, movements: movements, categories: categories,
                    rules: rules, accounts: accounts, imports: imports)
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

    private var monthPicker: some View {
        HStack {
            Button("Mese prima", systemImage: "chevron.left") { model.month = model.month.previous }
            Spacer()
            Text(model.monthName).font(.headline)
            Spacer()
            Button("Mese dopo", systemImage: "chevron.right") { model.month = model.month.next }
                .disabled(model.isCurrentMonth)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)  // in a List row, each button gets its own tap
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

/// An amount in its currency, with digits that line up.
struct MoneyText: View {
    let money: Money

    var body: some View {
        Text(money.amount, format: .currency(code: money.currency)).monospacedDigit()
    }
}
