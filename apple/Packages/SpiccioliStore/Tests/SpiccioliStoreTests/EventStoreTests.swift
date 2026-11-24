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
