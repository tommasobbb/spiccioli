import Foundation
import SpiccioliCore
import Testing

@testable import SpiccioliStore

let december1 = try! CalendarDay(year: 2026, month: 12, day: 1)

/// The bank's row for a coffee paid on `day` of December.
func decemberCoffee(_ amount: String = "-1.20", day: Int) -> MovementBlock {
    var block = bankCoffee(amount)
    let date = try! CalendarDay(year: 2026, month: 12, day: day)
    block.movement = Movement(
        id: block.id, accountID: bankID, sourceRecordID: UUID(), date: date, bookingDate: date,
        amount: block.movement.amount, originalAmount: nil, baseAmount: block.movement.amount,
        counterparty: "BAR MARIO SRL", description: "POS", title: nil, status: .booked,
        origin: .source, review: .new, mergedInto: nil, transferWith: nil,
        createdAt: block.movement.createdAt)
    return block
}

@Suite("Preferences in the store: the tracking start")
struct PreferencesStoreTests {
    @Test func everythingIsTrackedUntilAStartIsSet() throws {
        let store = try LocalStore.inMemory()

        #expect(try store.trackingWindow() == .always)
    }

    @Test func aStartSetOfflineIsSeenAtOnceAndOnlyTheLastOneWaits() throws {
        let store = try LocalStore.inMemory()

        try store.setTrackingStart(try CalendarDay(year: 2026, month: 11, day: 15))
        try store.setTrackingStart(december1)

        #expect(try store.trackingWindow() == TrackingWindow(start: december1))
        let pending = try store.pendingMutations()
        #expect(pending.count == 1)
        guard case .setTrackingStart(_, let day) = pending.first else {
            Issue.record("no tracking start waiting")
            return
        }
        #expect(day == december1)
    }

    @Test func everyMovementAgainWaitsAsNoDay() throws {
        let store = try LocalStore.inMemory()
        try store.setTrackingStart(december1)

        try store.setTrackingStart(nil)

        #expect(try store.trackingWindow() == .always)
        #expect(try store.pendingMutations().count == 1)
    }

    @Test func theStartSetOnAnotherDeviceArrivesFromTheServer() throws {
        let store = try LocalStore.inMemory()
        let preferences = Preferences(id: UUID(), trackingStart: december1)

        try store.apply(
            ChangePage(
                until: 2, hasMore: false,
                preferences: Synced(preferences, version: 2, deletedAt: nil)))

        #expect(try store.trackingWindow() == TrackingWindow(start: december1))
    }

    @Test func aPendingStartWinsOverTheServersUntilItIsSent() throws {
        let store = try LocalStore.inMemory()
        try store.apply(
            ChangePage(
                until: 2, hasMore: false,
                preferences: Synced(
                    Preferences(id: UUID(), trackingStart: december1), version: 2, deletedAt: nil)))

        try store.setTrackingStart(nil)

        #expect(try store.trackingWindow() == .always)
    }

    @Test func anAppliedStartStaysUntilTheServersRowReplacesIt() throws {
        let store = try LocalStore.inMemory()
        try store.setTrackingStart(december1)
        let pushed = try store.pendingMutations()

        try store.acknowledge(
            pushed: pushed, results: pushed.map { MutationResult(id: $0.id, outcome: .applied) })

        #expect(try store.pendingMutations().isEmpty)
        #expect(try store.trackingWindow() == TrackingWindow(start: december1))
        let fromServer = Preferences(id: UUID(), trackingStart: nil)
        let page = ChangePage(
            until: 3, hasMore: false, preferences: Synced(fromServer, version: 3, deletedAt: nil))
        try store.apply(page)
        #expect(try store.trackingWindow() == .always)
        let rows = try store.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM preferences")
        }
        #expect(rows == 1)
    }

    @Test func theHomeCardsAreSeenAtOnceAndOnlyTheLastOnesWait() throws {
        let store = try LocalStore.inMemory()
        #expect(try store.homeCards() == nil)

        try store.setHomeCards(["spent"])
        try store.setHomeCards(["pace", "spent"])

        #expect(try store.homeCards() == ["pace", "spent"])
        #expect(try store.pendingMutations().count == 1)
    }

    @Test func aWaitingTrackingStartAndWaitingHomeCardsDoNotReplaceEachOther() throws {
        let store = try LocalStore.inMemory()

        try store.setTrackingStart(december1)
        try store.setHomeCards(["pace"])

        #expect(try store.pendingMutations().count == 2)
        #expect(try store.trackingWindow() == TrackingWindow(start: december1))
        #expect(try store.homeCards() == ["pace"])
    }

    @Test func anEditSentChangesOnlyItsOwnField() throws {
        let store = try LocalStore.inMemory()
        let mine = Preferences(id: UUID(), trackingStart: december1, homeCards: ["spent"])
        try store.apply(
            ChangePage(
                until: 2, hasMore: false, preferences: Synced(mine, version: 2, deletedAt: nil)))
        func send() throws {
            let pushed = try store.pendingMutations()
            try store.acknowledge(
                pushed: pushed, results: pushed.map { MutationResult(id: $0.id, outcome: .applied) }
            )
        }

        try store.setTrackingStart(nil)
        try send()
        #expect(try store.homeCards() == ["spent"])

        try store.setTrackingStart(december1)
        try send()
        try store.setHomeCards([])
        try send()
        #expect(try store.trackingWindow() == TrackingWindow(start: december1))
        #expect(try store.homeCards() == [])  // an empty Home is not the default one
    }

    @Test func theHomeCardsOfAnotherDeviceArriveAndBothFieldsComeBackFromTheRow() throws {
        let store = try LocalStore.inMemory()
        let preferences = Preferences(
            id: UUID(), trackingStart: december1, homeCards: ["pace", "month_trend:6"])

        try store.apply(
            ChangePage(
                until: 2, hasMore: false,
                preferences: Synced(preferences, version: 2, deletedAt: nil)))

        #expect(try store.homeCards() == ["pace", "month_trend:6"])
        #expect(try store.trackingWindow() == TrackingWindow(start: december1))
    }

    @Test func theBalancesDoNotChange() throws {
        let store = try storeWithAccounts()
        try store.apply(page(2, [bankCoffee("-10.00", day: 20), decemberCoffee("-5.00", day: 2)]))
        let before = try store.balances()

        try store.setTrackingStart(december1)

        #expect(try store.balances() == before)
        #expect(try store.movementBlocks().count == 2)  // hidden is meaning: the rows stay
    }

    @Test func aSuggestionAllBeforeTheStartIsNotAskedOneWithATrackedHalfIs() throws {
        let (store, typed, fromBank) = try storeWithDinner()  // typed on the 20th, bank the 21st

        try store.setTrackingStart(december1)
        #expect(try store.suggestions().isEmpty)

        try store.setTrackingStart(try CalendarDay(year: 2026, month: 11, day: 21))
        #expect(try store.suggestions() == [Suggestion(.merge, typed.id, fromBank.id)])
    }
}
