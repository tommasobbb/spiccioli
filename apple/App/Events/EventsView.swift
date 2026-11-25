import SpiccioliCore
import SwiftUI

/// An event of the list to open (its destination is registered where the stack starts).
struct EventRoute: Hashable {
    let eventID: UUID
}

/// Trips and projects, each with what it cost me (my share). Opened from the Riepilogo.
struct EventsView: View {
    let model: EventsModel
    @State private var creating = false

    var body: some View {
        let active = model.events.filter { !$0.isArchived }
        let archived = model.events.filter(\.isArchived)
        List {
            if let message = model.message {
                Text(message).font(.footnote).foregroundStyle(.orange)
            }
            ForEach(active) { row($0) }
            if !archived.isEmpty {
                Section("Archiviati") {
                    ForEach(archived) { row($0) }
                }
            }
        }
        .overlay {
            if model.events.isEmpty {
                ContentUnavailableView(
                    "Nessun evento", systemImage: "suitcase",
                    description: Text(
                        "Un viaggio o un progetto: mettici le spese e vedi quanto ti è costato."))
            }
        }
        .navigationTitle("Eventi")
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
    }

    private func row(_ event: Event) -> some View {
        NavigationLink(value: EventRoute(eventID: event.id)) {
            LabeledContent {
                MoneyText(money: model.summary(of: event).total)
            } label: {
                Text(event.name)
                if let dates = event.datesText { Text(dates) }
            }
        }
    }
}

/// What an event cost me: the total (my share), by category, and the movements in it.
struct EventDetailView: View {
    let model: EventsModel
    let eventID: UUID
    @State private var editing = false
    @State private var suggestions: [Suggestion] = []

    var body: some View {
        Group {
            if let event = model.event(id: eventID) {
                content(event, summary: model.summary(of: event))
            } else {
                ContentUnavailableView("Evento non trovato", systemImage: "suitcase")
            }
        }
        .task(id: eventID) {
            await model.followSuggestions(for: eventID) { suggestions = $0 }
        }
    }

    private func content(_ event: Event, summary: EventSummary) -> some View {
        List {
            if let message = model.message {
                Text(message).font(.footnote).foregroundStyle(.orange)
            }
            Section {
                LabeledContent("Mi è costato") { MoneyText(money: summary.total) }
                    .fontWeight(.semibold)
                if let dates = event.datesText { LabeledContent("Date", value: dates) }
            } footer: {
                if summary.isProvisional {
                    Label(
                        "Provvisorio: per una spesa pagata anche per altri non so ancora "
                            + "quanto torna.",
                        systemImage: "hourglass"
                    )
                    .foregroundStyle(.orange)
                } else if event.isArchived {
                    Text("Archiviato: non si sceglie più per nuove spese.")
                }
            }
            if !summary.expenses.isEmpty {
                Section("Per categoria") {
                    SpendingChart(totals: summary.expenses, name: model.categoryName(of:))
                    ForEach(summary.expenses) { total in
                        LabeledContent(model.categoryName(of: total.categoryID)) {
                            MoneyText(money: total.amount)
                        }
                    }
                }
            }
            if !suggestions.isEmpty {
                Section("Forse ne fanno parte (\(suggestions.count))") {
                    ForEach(suggestions) { suggestion in
                        if let block = model.block(of: suggestion) {
                            EventSuggestionRow(block: block) {
                                model.accept(suggestion)
                            } onDismiss: {
                                model.dismiss(suggestion)
                            }
                        }
                    }
                }
            }
            if !summary.lines.isEmpty {
                Section("Movimenti") {
                    ForEach(summary.lines) { line in
                        NavigationLink(value: line.block.id) { SummaryLineRow(line: line) }
                    }
                }
            }
            Section {
                Button(
                    event.isArchived ? "Ripristina" : "Archivia",
                    systemImage: event.isArchived ? "tray.and.arrow.up" : "archivebox"
                ) {
                    model.setArchived(event, !event.isArchived)
                }
            }
        }
        .navigationTitle(event.name)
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
}

/// An expense paid in the event's days: when, where, how much, and the two answers.
struct EventSuggestionRow: View {
    let block: MovementBlock
    let onAccept: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        let movement = block.movement
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(movement.displayTitle).lineLimit(1)
                    Text(movement.date.startOfDay(), format: .dateTime.day().month(.abbreviated))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(movement.amount.amount, format: .currency(code: movement.amount.currency))
                    .monospacedDigit()
            }
            HStack {
                Button("Aggiungi", action: onAccept).buttonStyle(.borderedProminent)
                Button("No", action: onDismiss).buttonStyle(.bordered)
            }
        }
        .padding(.vertical, 2)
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

    var body: some View {
        Form {
            if let message {
                Text(message).font(.footnote).foregroundStyle(.orange)
            }
            TextField("Nome (es. Amsterdam)", text: $name)
            Toggle("Date", isOn: $hasDates)
            if hasDates {
                DatePicker("Dal", selection: $start, displayedComponents: .date)
                Toggle("In corso", isOn: $goingOn)
                if !goingOn {
                    DatePicker("Al", selection: $end, in: start..., displayedComponents: .date)
                }
            }
        }
        .navigationTitle(title)
        .onAppear(perform: load)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Salva") {
                    let days =
                        hasDates ? (CalendarDay(start), goingOn ? nil : CalendarDay(end)) : nil
                    if onSave(name, days?.0, days?.1) { dismiss() }
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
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
