import Foundation
import SpiccioliCore
import Testing

@testable import SpiccioliStore

let revolutID = UUID()

func revolut() -> Account {
    Account(
        id: revolutID, connectionID: UUID(), name: "Revolut", type: .current, feed: .bank,
        currency: "EUR")
}

/// A top-up of Revolut from the bank: −100 € on one, +100 € on the other.
func topUp() -> (out: MovementBlock, into: MovementBlock) {
    let out = bankCoffee("-100.00", day: 20)
    var into = bankCoffee("100.00", day: 21)
    into.movement = Movement(
        id: into.id, accountID: revolutID, sourceRecordID: UUID(), date: into.movement.date,
        bookingDate: into.movement.bookingDate, amount: into.movement.amount,
        originalAmount: nil, baseAmount: into.movement.amount, counterparty: "Top-up",
        description: "", title: nil, status: .booked, origin: .source, review: .new,
        mergedInto: nil, transferWith: nil, createdAt: into.movement.createdAt)
    return (out, into)
}

/// A dinner I typed for 30 €, and the bank's row a day later for 33 € (with the tip).
func storeWithDinner() throws -> (LocalStore, typed: MovementBlock, bank: MovementBlock) {
    let store = try storeWithAccounts()
    let typed = typedCoffee("-30.00", on: bank(), day: 20)
    try store.saveTypedMovement(typed)
    let fromBank = bankCoffee("-33.00", now: Date() + 60)
    try store.apply(page(2, [fromBank]))
    return (store, typed, fromBank)
}

@Suite("Suggestions in the store")
struct SuggestionStoreTests {
    @Test func aDinnerWithTheTipIsAskedAboutAndYesMergesIt() throws {
        let (store, typed, fromBank) = try storeWithDinner()
        try store.applyAutomations()  // not sure enough to merge on its own
        #expect(try store.suggestions() == [Suggestion(.merge, typed.id, fromBank.id)])

        try store.accept(Suggestion(.merge, typed.id, fromBank.id))

        let blocks = try store.movementBlocks()
        #expect(blocks.map(\.id) == [typed.id])
        #expect(blocks[0].movement.amount == eur("-33.00"))
        #expect(blocks[0].splits.map(\.amount) == [eur("-33.00")])
        #expect(try store.suggestions().isEmpty)
    }

    @Test func noHidesItAtOnceEvenOffline() throws {
        let (store, typed, fromBank) = try storeWithDinner()

        try store.dismiss(Suggestion(.merge, fromBank.id, typed.id))

        #expect(try store.suggestions().isEmpty)
        #expect(try store.movementBlocks().count == 2)
        #expect(try store.pendingEditCount() == 2)  // the typed dinner, and the no
    }

    @Test func yesToATopUpLinksBothHalvesAtOnce() throws {
        let store = try storeWithAccounts()
        try store.apply(
            ChangePage(
                until: 2, hasMore: false, accounts: [Synced(revolut(), version: 2, deletedAt: nil)]
            ))
        let (out, into) = topUp()
        try store.apply(page(3, [out, into]))
        #expect(try store.suggestions() == [Suggestion(.transfer, out.id, into.id)])

        try store.accept(Suggestion(.transfer, out.id, into.id))

        let blocks = Dictionary(
            uniqueKeysWithValues: try store.movementBlocks().map { ($0.id, $0) })
        #expect(blocks[out.id]?.movement.transferWith == into.id)
        #expect(blocks[into.id]?.movement.transferWith == out.id)
        #expect(blocks[out.id]?.splits.map(\.transferAccountID) == [revolutID])
        #expect(blocks[into.id]?.splits.map(\.transferAccountID) == [bankID])
        #expect(try store.suggestions().isEmpty)
    }
}

@Suite("Suggestions and the sync")
struct SuggestionSyncTests {
    @Test func aNoOnThePhoneIsANoOnTheMac() async throws {
        let server = FakeServer()
        await server.add(bank())
        let mine = typedCoffee("-30.00", on: bank(), day: 20)
        let phone = try LocalStore.inMemory()
        let mac = try LocalStore.inMemory()
        let phoneEngine = SyncEngine(store: phone, remote: server)
        let macEngine = SyncEngine(store: mac, remote: server)
        try await phoneEngine.sync()
        try phone.saveTypedMovement(mine)
        try await phoneEngine.sync()
        let fromBank = await server.arriveFromBank(bankCoffee("-33.00", now: Date() + 60))
        try await phoneEngine.sync()
        try await macEngine.sync()
        #expect(try mac.suggestions().count == 1)

        try phone.dismiss(Suggestion(.merge, mine.id, fromBank.id))
        try await phoneEngine.sync()
        try await macEngine.sync()

        #expect(await server.dismissalCount() == 1)
        #expect(try mac.suggestions().isEmpty)
        #expect(try phone.suggestions().isEmpty)
        #expect(try phone.pendingEditCount() == 0)
    }

    @Test func aLinkReachesTheServerOnBothHalves() async throws {
        let server = FakeServer()
        await server.add(bank())
        await server.add(revolut())
        let (out, into) = topUp()
        await server.arriveFromBank(out)
        await server.arriveFromBank(into)
        let phone = try LocalStore.inMemory()
        let engine = SyncEngine(store: phone, remote: server)
        try await engine.sync()

        try phone.accept(Suggestion(.transfer, out.id, into.id))
        try await engine.sync()

        #expect(await server.block(out.id)?.movement.transferWith == into.id)
        #expect(await server.block(into.id)?.movement.transferWith == out.id)
        #expect(await server.block(into.id)?.splits.map(\.kind) == [.transfer])
        #expect(try phone.pendingEditCount() == 0)
        #expect(try phone.suggestions().isEmpty)
    }
}
