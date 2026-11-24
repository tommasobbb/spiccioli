import Foundation
import SpiccioliCore
import Testing

@testable import SpiccioliStore

private func withEvents(_ page: ChangePage, _ events: [Event]) -> ChangePage {
    ChangePage(
        until: page.until, hasMore: page.hasMore, accounts: page.accounts,
        events: events.map { Synced($0, version: page.until, deletedAt: nil) },
        movements: page.movements)
}

@Suite("Events in the store")
struct EventStoreTests {
    let october1 = try! CalendarDay(year: 2026, month: 10, day: 1)
    let october4 = try! CalendarDay(year: 2026, month: 10, day: 4)

    @Test func anEventCreatedOfflineShowsAtOnceAndWaitsToGoUp() throws {
        let store = try LocalStore.inMemory()

        let trip = try store.createEvent(
            named: " Amsterdam ", startDate: october1, endDate: october4)

        #expect(trip.name == "Amsterdam")
        #expect(try store.events() == [trip])
        #expect(try store.pendingMutations().map(\.target) == [.event(trip.id)])
    }

    @Test func anEventNeedsANameAndDatesInOrder() throws {
        let store = try LocalStore.inMemory()

        #expect(throws: StoreError.nameRequired) { try store.createEvent(named: "  ") }
        #expect(throws: StoreError.invalidDates) {
            try store.createEvent(named: "Amsterdam", startDate: october4, endDate: october1)
        }
    }

    @Test func anEventSurvivesThePullThatBringsItBack() throws {
        let store = try LocalStore.inMemory()
        let trip = try store.createEvent(named: "Amsterdam", startDate: october1)
        let pushed = try store.pendingMutations()
        try store.acknowledge(
            pushed: pushed, results: [MutationResult(id: pushed[0].id, outcome: .applied)])

        try store.apply(withEvents(page(2, []), [trip]))

        #expect(try store.events() == [trip])
        #expect(try store.pendingMutations().isEmpty)
    }

    @Test func anArchivedEventLeavesThePickerButStaysOnItsSplits() throws {
        let store = try LocalStore.inMemory()
        let trip = try store.createEvent(named: "Amsterdam")
        let block = coffee()
        try store.apply(page(1, [block]))
        var splits = block.splits
        splits[0].kind = .expense
        splits[0].eventID = trip.id
        try store.replaceSplits(splits, movementID: block.id)
        var archived = trip
        archived.archivedAt = Date()

        try store.updateEvent(archived)

        #expect(try store.events() == [archived])
        #expect(Events.choosable(try store.events()).isEmpty)
        #expect(try store.movementBlocks().first?.splits[0].eventID == trip.id)
    }

    @Test func aSplitCannotNameAnEventIDoNotHave() throws {
        let store = try LocalStore.inMemory()
        let block = coffee()
        try store.apply(page(1, [block]))
        var splits = block.splits
        splits[0].kind = .expense
        splits[0].eventID = UUID()

        #expect(throws: StoreError.eventNotFound) {
            try store.replaceSplits(splits, movementID: block.id)
        }
    }

    // MARK: Suggestions by date

    let november20 = try! CalendarDay(year: 2026, month: 11, day: 20)

    /// A trip over the coffee's day, and the coffee classified as an expense, both stored.
    func tripWithACoffee() throws -> (LocalStore, Event, MovementBlock) {
        let store = try LocalStore.inMemory()
        let trip = Event(id: UUID(), name: "Torino", startDate: november20, endDate: november20)
        let block = coffee(splits: [split("-1.20")])
        try store.apply(withEvents(page(1, [block]), [trip]))
        return (store, trip, block)
    }

    @Test func anExpenseInTheEventsDaysIsProposedOnlyThere() throws {
        let (store, trip, block) = try tripWithACoffee()

        #expect(try store.eventSuggestions(for: trip.id) == [Suggestion(.event, block.id, trip.id)])
        #expect(try store.suggestions().isEmpty)
    }

    @Test func aYesPutsTheExpenseInTheEventOfflineAndWaitsToGoUp() throws {
        let (store, trip, block) = try tripWithACoffee()
        let suggestion = try #require(try store.eventSuggestions(for: trip.id).first)

        try store.acceptEventSuggestion(suggestion)

        let saved = try #require(try store.movementBlocks().first { $0.id == block.id })
        #expect(saved.splits.map(\.eventID) == [trip.id])
        #expect(saved.splits.map(\.classifiedBy) == [.user])
        #expect(try store.eventSuggestions(for: trip.id).isEmpty)
        #expect(try store.pendingMutations().map(\.target) == [.movement(block.id)])
    }

    @Test func aNoHidesTheSuggestionOfflineAndWaitsToGoUp() throws {
        let (store, trip, _) = try tripWithACoffee()
        let suggestion = try #require(try store.eventSuggestions(for: trip.id).first)

        try store.dismiss(suggestion)

        #expect(try store.eventSuggestions(for: trip.id).isEmpty)
        #expect(try store.pendingMutations().map(\.target) == [.suggestion(suggestion.id)])
    }

    @Test func aSplitInAnEventComesBackFromTheServer() throws {
        let store = try LocalStore.inMemory()
        let trip = Event(id: UUID(), name: "Amsterdam")
        var block = coffee()
        block.splits[0].kind = .expense
        block.splits[0].eventID = trip.id

        try store.apply(withEvents(page(1, [block]), [trip]))

        #expect(try stored(store, block.id) == block)
    }
}
