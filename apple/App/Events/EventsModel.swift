import Foundation
import Observation
import SpiccioliCore
import SpiccioliStore

/// The events (trips, projects) as the local store has them, with this device's pending edits
/// on top, and editing them offline. What an event cost me is computed by the Core
/// (`Events.summary`) from the movements the app already follows, so it changes with every pull
/// and edit. The expenses paid in an event's days are proposed in its detail. One instance for
/// the whole app: the split editor picks events too.
@Observable @MainActor
final class EventsModel {
    /// In the order of the list (`Events.sorted`): recent trips first, archived ones last.
    private(set) var events: [Event] = []
    /// Payments in another currency that may be a trip, proposed in the Riepilogo as a new event
    /// (`TripSuggestions`), the most recent first.
    private(set) var trips: [TripProposal] = []
    var message: String?
    private let store: LocalStore
    private let engine: SyncEngine
    private let movements: MovementsModel
    private let categories: CategoriesModel
    private let accounts: AccountsModel
    private let toasts: ToastCenter

    init(
        store: LocalStore, engine: SyncEngine, movements: MovementsModel,
        categories: CategoriesModel, accounts: AccountsModel, toasts: ToastCenter
    ) {
        self.store = store
        self.engine = engine
        self.movements = movements
        self.categories = categories
        self.accounts = accounts
        self.toasts = toasts
    }

    /// Follows the store for as long as the app runs.
    func observe() async {
        do {
            for try await events in store.eventUpdates() {
                self.events = events
            }
        } catch is CancellationError {
            return
        } catch {
            message = "Lettura degli eventi non riuscita."
        }
    }

    /// Follows the trips to propose for as long as the app runs.
    func observeTrips() async {
        do {
            for try await found in store.tripSuggestionUpdates(baseCurrency: accounts.baseCurrency)
            {
                trips = found
            }
        } catch is CancellationError {
            return
        } catch {
            message = "Lettura dei viaggi non riuscita."
        }
    }

    /// The event a "yes" to a trip proposes, not saved yet: "Viaggio", from the first payment to
    /// the last, or going on when the last one is recent.
    func draftEvent(from trip: TripProposal) -> Event {
        let dates = TripSuggestions.dates(of: trip, today: CalendarDay(Date()))
        return Event(id: trip.id, name: "Viaggio", startDate: dates.start, endDate: dates.end)
    }

    /// No to a trip: its payments are not proposed together again, on any device.
    func dismissTrip(_ trip: TripProposal) {
        edit { try store.dismissTrip(trip) }
    }

    /// What a split can be put in: archived events are not offered.
    var choosable: [Event] { Events.choosable(events) }

    func event(id: UUID?) -> Event? {
        id.flatMap { id in events.first { $0.id == id } }
    }

    func summary(of event: Event) -> EventSummary {
        Events.summary(
            of: event, blocks: movements.blocks, categories: categories.tree,
            baseCurrency: accounts.baseCurrency, window: movements.window)
    }

    /// Follows the expenses that may belong to an event (paid in its days, `EventSuggestions`)
    /// for as long as its detail is open.
    func followSuggestions(for eventID: UUID, _ update: ([Suggestion]) -> Void) async {
        do {
            for try await found in store.eventSuggestionUpdates(for: eventID) { update(found) }
        } catch is CancellationError {
            return
        } catch {
            message = "Lettura dei suggerimenti non riuscita."
        }
    }

    /// The movement a suggestion proposes, as the app follows it.
    func block(of suggestion: Suggestion) -> MovementBlock? {
        movements.blocks.first { $0.id == suggestion.a || $0.id == suggestion.b }
    }

    /// Yes: the event goes on the movement's free expense splits.
    func accept(_ suggestion: Suggestion) {
        edit { try store.acceptEventSuggestion(suggestion) }
    }

    /// No: it is not proposed again, on any device.
    func dismiss(_ suggestion: Suggestion) {
        edit { try store.dismiss(suggestion) }
    }

    func categoryName(of categoryID: UUID?) -> String {
        guard let categoryID else { return "Senza categoria" }
        return categories.category(id: categoryID)?.displayName ?? "Categoria"
    }

    /// The pastel of a category in the breakdown.
    func look(of categoryID: UUID?) -> CategoryLook {
        categories.look(of: categoryID) ?? .unclassified
    }

    /// The badge of a movement in the event's lists.
    func look(of block: MovementBlock) -> CategoryLook {
        categories.look(of: block.splits)
    }

    func accountName(of movement: Movement) -> String? {
        accounts.account(id: movement.accountID)?.displayName
    }

    /// A new event, saved now and sent at the next sync. Nil when it cannot be saved (no name,
    /// the end before the start): `message` says why.
    @discardableResult
    func create(name: String, startDate: CalendarDay?, endDate: CalendarDay?) -> Event? {
        var created: Event?
        edit {
            created = try store.createEvent(named: name, startDate: startDate, endDate: endDate)
        }
        return created
    }

    /// Rename or new dates. False when it cannot be saved: `message` says why.
    @discardableResult
    func update(_ event: Event) -> Bool {
        edit { try store.updateEvent(event) }
    }

    /// Archived, it is no longer offered for new splits; those that have it keep it.
    func setArchived(_ event: Event, _ archived: Bool) {
        var changed = event
        changed.archivedAt = archived ? Date() : nil
        update(changed)
    }

    /// Gone for good once the toast is: its splits stay, without an event. False when it cannot
    /// be deleted.
    @discardableResult
    func delete(_ event: Event) -> Bool {
        var held: HeldEdits?
        guard edit({ held = try store.deleteEvent(id: event.id) }), let held else { return false }
        toasts.play(.light)
        toasts.show(
            "Evento eliminato: \(event.name)",
            undo: ToastCenter.Undo(
                perform: { self.edit { try self.store.takeBack(held) } },
                expire: { self.edit { self.store.release(held) } }))
        return true
    }

    /// Saves locally (the screen updates at once), then tries to send it.
    @discardableResult
    private func edit(_ change: () throws -> Void) -> Bool {
        do {
            try change()
            message = nil
        } catch {
            message = Self.message(for: error)
            return false
        }
        Task {
            if let note = await syncNote(engine, reportingUnreachable: false) { message = note }
        }
        return true
    }

    private static func message(for error: any Error) -> String {
        switch error {
        case StoreError.nameRequired: "Serve un nome."
        case StoreError.invalidDates: "La fine viene prima dell'inizio."
        case StoreError.eventNotFound: "Evento non trovato."
        default: "Modifica non salvata."
        }
    }
}

extension Event {
    /// "1–4 ott 2026", "dal 1 ott 2026", "fino al 4 ott 2026", or nil without dates.
    var datesText: String? {
        let format = { (day: CalendarDay) in
            day.startOfDay().formatted(.dateTime.day().month(.abbreviated).year())
        }
        switch (startDate, endDate) {
        case (let start?, let end?) where start == end: return format(start)
        case (let start?, let end?): return "\(format(start)) – \(format(end))"
        case (let start?, nil): return "dal \(format(start))"
        case (nil, let end?): return "fino al \(format(end))"
        case (nil, nil): return nil
        }
    }
}
