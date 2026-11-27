import SpiccioliCore
import SwiftUI

/// An event of the list to open (its destination is registered where the stack starts).
struct EventRoute: Hashable {
    let eventID: UUID
}

/// Trips and projects, each a card with what it cost me (my share): the first one (going on, or
/// the most recent) in cobalt, the archived ones in a quiet list at the bottom. Trips not made
/// into an event yet are proposed on top. Opened from Home and from Tu.
struct EventsView: View {
    let model: EventsModel
    @State private var creating = false
    /// The trip whose new event is being named.
    @State private var creatingTrip: TripProposal?

    var body: some View {
        let active = model.events.filter { !$0.isArchived }
        let archived = model.events.filter(\.isArchived)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let message = model.message {
                    Text(message).typeStyle(.body).card(.attention)
                }
                ForEach(model.trips) { trip in
                    TripSuggestionCard(trip: trip) {
                        creatingTrip = trip
                    } onDismiss: {
                        model.dismissTrip(trip)
                    }
                }
                if model.events.isEmpty {
                    EmptyState(
                        title: "Nessun evento",
                        text:
                            "Un viaggio o un progetto: mettici le spese e vedi quanto ti è costato.",
                        mood: .sleepy
                    ) {
                        Button("Nuovo evento") { creating = true }.buttonStyle(.primary)
                    }
                    .card()
                }
                ForEach(active) { event in
                    NavigationLink(value: EventRoute(eventID: event.id)) {
                        if event.id == active.first?.id {
                            featuredCard(event)
                        } else {
                            eventCard(event)
                        }
                    }
                }
                if !archived.isEmpty {
                    Text("Archiviati").typeStyle(.section).padding(.top, Spacing.small)
                    DividedRows {
                        ForEach(archived) { event in
                            NavigationLink(value: EventRoute(eventID: event.id)) {
                                archivedRow(event)
                            }
                        }
                    }
                    .padding(.horizontal, Spacing.regular)
                    .card(padding: 0)
                }
            }
            .buttonStyle(.plain)  // links keep the cards' colours, not the tint
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.small)
        }
        .background(Palette.background)
        .screenTitle("Eventi")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Nuovo evento", systemImage: "plus") { creating = true }
            }
        }
        .sheet(isPresented: $creating) {
            NavigationStack {
                EventFormView(title: "Nuovo evento", event: nil, message: model.message) {
                    name, start, end in
                    model.create(name: name, startDate: start, endDate: end) != nil
                }
            }
        }
        .sheet(item: $creatingTrip) { trip in
            NavigationStack {
                EventFormView(
                    title: "Nuovo evento", event: model.draftEvent(from: trip),
                    message: model.message
                ) { name, start, end in
                    model.create(name: name, startDate: start, endDate: end) != nil
                }
            }
        }
    }

    /// The first event: cobalt, with the plane, the dates on top and the total big.
    private func featuredCard(_ event: Event) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let dates = event.datesText {
                // The Text's own colour wins over the muted one of the type style.
                Text(dates).foregroundStyle(Palette.onAccent.opacity(0.8)).typeStyle(.label)
            }
            Text(event.name)
                .font(AppFont.display(26, relativeTo: .title))
                .padding(.bottom, 18)
                .padding(.trailing, 100)  // clear of the plane
            HeroAmount(money: model.summary(of: event).total, size: 32)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(.accent)
        .overlay(alignment: .topTrailing) {
            Doodle.plane(width: 120).padding(.top, 18)
        }
    }

    /// Every other event going on: a white card, the same order of things as the featured one.
    private func eventCard(_ event: Event) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let dates = event.datesText {
                Text(dates).typeStyle(.label)
            }
            Text(event.name)
                .font(AppFont.display(22, relativeTo: .title2))
                .foregroundStyle(Palette.ink)
                .padding(.bottom, 12)
            HeroAmount(money: model.summary(of: event).total, size: 28)
                .foregroundStyle(Palette.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    /// "Weekend a Torino", "giugno 2026 · 186,20 €".
    private func archivedRow(_ event: Event) -> some View {
        let total = model.summary(of: event).total
        let amount = total.amount.formatted(.currency(code: total.currency))
        return ActionRowLabel(
            title: event.name, systemImage: "airplane",
            detail: [event.datesText, amount].compactMap { $0 }.joined(separator: " · "),
            opensPage: true)
    }
}

/// What an event cost me: the total (my share) on a cobalt card, by category, the expenses that
/// may belong to it, and the movements in it.
struct EventDetailView: View {
    let model: EventsModel
    let eventID: UUID
    @State private var editing = false
    @State private var suggestions: [Suggestion] = []
    /// "Tutti e 23": every movement, not only the most recent ones.
    @State private var showingAllLines = false

    private static let linesShown = 5

    var body: some View {
        Group {
            if let event = model.event(id: eventID) {
                content(event, summary: model.summary(of: event))
            } else {
                EmptyState(title: "Evento non trovato", text: "Forse è stato eliminato.")
                    .card()
                    .padding(Spacing.screen)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .background(Palette.background)
            }
        }
        .task(id: eventID) {
            await model.followSuggestions(for: eventID) { suggestions = $0 }
        }
    }

    private func content(_ event: Event, summary: EventSummary) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let message = model.message {
                    Text(message).typeStyle(.body).card(.attention)
                }
                hero(event, summary: summary)
                if let note = note(event, summary: summary) {
                    Text(note).typeStyle(.caption).padding(.horizontal, Spacing.tight)
                }
                if !summary.expenses.isEmpty {
                    sectionTitle("Per categoria")
                    breakdown(summary)
                }
                if !suggestions.isEmpty {
                    sectionTitle("Forse ne fanno parte")
                    suggestionsCard
                }
                if !summary.lines.isEmpty {
                    linesHeader(count: summary.lines.count)
                    linesCard(summary.lines)
                }
                DividedRows {
                    Button {
                        model.setArchived(event, !event.isArchived)
                    } label: {
                        ActionRowLabel(
                            title: event.isArchived ? "Ripristina" : "Archivia",
                            systemImage: event.isArchived ? "tray.and.arrow.up" : "archivebox",
                            detail: event.isArchived
                                ? "Torna tra gli eventi da scegliere"
                                : "Non si sceglie più per nuove spese")
                    }
                }
                .padding(.horizontal, Spacing.regular)
                .card(padding: 0)
                .padding(.top, Spacing.small)
            }
            .buttonStyle(.plain)  // links keep the rows' colours, not the tint
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.small)
        }
        .background(Palette.background)
        .screenTitle(event.name)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Modifica") { editing = true }
            }
        }
        .sheet(isPresented: $editing) {
            NavigationStack {
                EventFormView(title: "Modifica evento", event: event, message: model.message) {
                    name, start, end in
                    var changed = event
                    changed.name = name
                    changed.startDate = start
                    changed.endDate = end
                    return model.update(changed)
                }
            }
        }
    }

    // MARK: Hero

    /// The dates, the name, and "Mi è costato" big, with the plane.
    private func hero(_ event: Event, summary: EventSummary) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let dates = event.datesText {
                // The Text's own colour wins over the muted one of the type style.
                Text(dates).foregroundStyle(Palette.onAccent.opacity(0.8)).typeStyle(.label)
            }
            Text(event.name)
                .font(AppFont.display(36, relativeTo: .largeTitle))
                .tracking(-1)
                .padding(.trailing, 110)  // clear of the plane
                .padding(.bottom, 14)
            Text("Mi è costato")
                .font(AppFont.text(13, weight: .bold, relativeTo: .subheadline))
                .opacity(0.85)
            HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                HeroAmount(money: summary.total, size: 52)
                Spacer(minLength: 0)
                if summary.isProvisional {
                    Pill(title: "Provvisorio", tone: .plain)
                } else if event.isArchived {
                    Pill(title: "Archiviato", tone: .plain)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(.accent, padding: 20)
        .overlay(alignment: .topTrailing) {
            Doodle.plane(width: 140).padding(.top, 26)
        }
    }

    /// Why the total may change, or why the event is no longer offered.
    private func note(_ event: Event, summary: EventSummary) -> String? {
        if summary.isProvisional {
            return "Provvisorio: per una spesa pagata anche per altri non so ancora quanto torna."
        }
        return event.isArchived ? "Archiviato: non si sceglie più per nuove spese." : nil
    }

    // MARK: Sections

    private func sectionTitle(_ title: String) -> some View {
        Text(title).typeStyle(.section).padding(.top, Spacing.small)
    }

    /// One bar split by category, then each category with its amount (as Home's "Dove sono
    /// andati").
    private func breakdown(_ summary: EventSummary) -> some View {
        VStack(spacing: 0) {
            CategoryBar(
                segments: summary.expenses.map { total in
                    CategorySegment(
                        id: total.categoryID, color: model.look(of: total.categoryID).tint,
                        value: total.amount.amount)
                }
            )
            .padding(.bottom, Spacing.small)
            ForEach(summary.expenses) { total in
                Divider().overlay(Palette.hairline)
                LegendRow(
                    color: model.look(of: total.categoryID).tint,
                    title: model.categoryName(of: total.categoryID), amount: total.amount)
            }
        }
        .card()
    }

    private var suggestionsCard: some View {
        DividedRows {
            ForEach(suggestions) { suggestion in
                if let block = model.block(of: suggestion) {
                    EventSuggestionRow(
                        block: block, look: model.look(of: block),
                        account: model.accountName(of: block.movement)
                    ) {
                        model.accept(suggestion)
                    } onDismiss: {
                        model.dismiss(suggestion)
                    }
                }
            }
        }
        .padding(.horizontal, Spacing.regular)
        .card(padding: 0)
    }

    /// "Movimenti", and "Tutti e 23" when there are more than the card shows.
    private func linesHeader(count: Int) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Movimenti").typeStyle(.section)
            Spacer()
            if count > Self.linesShown {
                Button(showingAllLines ? "Meno" : "Tutti e \(count)") {
                    withAnimation(.snappy) { showingAllLines.toggle() }
                }
                .font(AppFont.text(14, weight: .bold, relativeTo: .subheadline))
                .foregroundStyle(Palette.accent)
            }
        }
        .padding(.top, Spacing.small)
    }

    private func linesCard(_ lines: [SummaryLine]) -> some View {
        let shown = showingAllLines ? lines : Array(lines.prefix(Self.linesShown))
        return DividedRows {
            ForEach(shown) { line in
                NavigationLink(value: line.block.id) {
                    SummaryLineRow(
                        line: line, look: model.look(of: line.block),
                        context: context(of: line.block.movement))
                }
            }
        }
        .padding(.horizontal, Spacing.regular)
        .padding(.vertical, Spacing.tight)
        .card(padding: 0)
    }

    /// "3 ott · Fineco".
    private func context(of movement: Movement) -> String {
        [
            movement.date.startOfDay().formatted(.dateTime.day().month(.abbreviated)),
            model.accountName(of: movement),
        ]
        .compactMap { $0 }
        .joined(separator: " · ")
    }
}

/// An expense paid in the event's days: its badge, where, when and how much, and the two
/// answers ("Sì" in cobalt: it confirms).
struct EventSuggestionRow: View {
    let block: MovementBlock
    let look: CategoryLook
    let account: String?
    let onAccept: () -> Void
    let onDismiss: () -> Void

    private var movement: Movement { block.movement }

    /// "ven 3 ott · Revolut · −12,30 €".
    private var notes: String {
        let amount = movement.amount.amount.formatted(
            .currency(code: movement.amount.currency).sign(strategy: .always()))
        return [
            movement.date.startOfDay().formatted(.dateTime.weekday().day().month(.abbreviated)),
            account, amount,
        ]
        .compactMap { $0 }
        .joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: Spacing.medium) {
            CategoryBadge(look: look)
            VStack(alignment: .leading, spacing: 2) {
                Text(movement.displayTitle).typeStyle(.strong).lineLimit(1)
                Text(notes).typeStyle(.caption).lineLimit(1)
            }
            Spacer(minLength: Spacing.small)
            HStack(spacing: 6) {
                Button("No", action: onDismiss).buttonStyle(.ghost(.small))
                Button("Sì", action: onAccept).buttonStyle(.primary(.small))
            }
        }
        .padding(.vertical, 10)
    }
}

/// The name and the optional dates of an event, new or changed (an event going on has no end).
/// `event` fills the form, also with a draft not saved yet. `onSave` returns false when it
/// could not be saved: the form stays open and the model's message says why.
struct EventFormView: View {
    let title: String
    let event: Event?
    let message: String?
    let onSave: (String, CalendarDay?, CalendarDay?) -> Bool
    @State private var name = ""
    @State private var hasDates = false
    @State private var goingOn = false
    @State private var start = Date()
    @State private var end = Date()
    @State private var loaded = false
    @Environment(\.dismiss) private var dismiss

    private var canSave: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let message {
                    Text(message).typeStyle(.body).card(.attention)
                }
                VStack(alignment: .leading, spacing: Spacing.small) {
                    Text("Nome").typeStyle(.label)
                    TextField("es. Amsterdam", text: $name)
                        .font(AppFont.text(16, weight: .semibold))
                        .inputField(height: 52)
                }
                .card()
                datesCard
                Text("Con le date ti propongo le spese fatte in quei giorni.")
                    .typeStyle(.caption)
                    .padding(.horizontal, Spacing.tight)
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.small)
        }
        .background(Palette.background)
        .safeAreaInset(edge: .bottom) {
            Button("Salva", action: save)
                .buttonStyle(.primary(.regular, fullWidth: true))
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.small)
                .background(Palette.background)
        }
        .screenTitle(title)
        .onAppear(perform: load)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
        }
    }

    /// "Date", then from when and until when (no end while it goes on).
    private var datesCard: some View {
        DividedRows {
            Toggle("Date", isOn: $hasDates.animation(.snappy))
                .rowPadding()
            if hasDates {
                DatePicker("Dal", selection: $start, displayedComponents: .date)
                    .rowPadding()
                Toggle("In corso", isOn: $goingOn.animation(.snappy))
                    .rowPadding()
                if !goingOn {
                    DatePicker("Al", selection: $end, in: start..., displayedComponents: .date)
                        .rowPadding()
                }
            }
        }
        .typeStyle(.strong)
        .tint(Palette.accent)
        .padding(.horizontal, Spacing.regular)
        .card(padding: 0)
    }

    private func save() {
        let days = hasDates ? (CalendarDay(start), goingOn ? nil : CalendarDay(end)) : nil
        if onSave(name, days?.0, days?.1) { dismiss() }
    }

    /// The event's values, once: the form keeps what I type afterwards.
    private func load() {
        guard !loaded, let event else { return }
        loaded = true
        name = event.name
        if let first = event.startDate ?? event.endDate {
            hasDates = true
            start = first.startOfDay()
            end = (event.endDate ?? first).startOfDay()
            goingOn = event.startDate != nil && event.endDate == nil
        }
    }
}
