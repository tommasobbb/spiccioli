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

/// A 100 € dinner I paid for four, and 25 € that came in from the bank five days later.
func dinnerForFour() -> (dinner: MovementBlock, back: MovementBlock) {
    var dinner = bankCoffee("-100.00", day: 10)
    dinner.splits[0].kind = .expense
    dinner.splits[0].classifiedBy = .user
    dinner.splits[0].advance = Advance(mode: .equalSplit(parts: 4))
    return (dinner, bankCoffee("25.00", day: 15))
}

let paypalID = UUID()

/// PayPal through Enable Banking: a wallet with no currency of its own.
func paypal() -> Account {
    Account(
        id: paypalID, connectionID: UUID(), name: "PayPal", type: .wallet, feed: .bank,
        currency: "XXX")
}

/// Case 3: 30 € paid on PayPal with the card, −30 € on each.
func storeWithPayPalPurchase() throws -> (LocalStore, card: MovementBlock, shop: MovementBlock) {
    let store = try storeWithAccounts()
    try store.apply(
        ChangePage(
            until: 2, hasMore: false, accounts: [Synced(paypal(), version: 2, deletedAt: nil)]))
    let card = bankCoffee("-30.00", day: 20)
    var shop = bankCoffee("-30.00", day: 21)
    shop.movement = Movement(
        id: shop.id, accountID: paypalID, sourceRecordID: UUID(), date: shop.movement.date,
        bookingDate: shop.movement.bookingDate, amount: shop.movement.amount,
        originalAmount: nil, baseAmount: shop.movement.amount, counterparty: "Negozio",
        description: "", title: nil, status: .booked, origin: .source, review: .new,
        mergedInto: nil, transferWith: nil, createdAt: shop.movement.createdAt)
    try store.apply(page(3, [card, shop]))
    return (store, card, shop)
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

    @Test func yesToPayingWithPayPalPutsTheHalfOnPayPalAtOnceEvenOffline() throws {
        let (store, card, shop) = try storeWithPayPalPurchase()
        let suggestion = Suggestion(.funding, card.id, shop.id)
        #expect(try store.suggestions() == [suggestion])

        try store.accept(suggestion)

        let blocks = Dictionary(
            uniqueKeysWithValues: try store.movementBlocks().map { ($0.id, $0) })
        #expect(blocks[card.id]?.splits.map(\.transferAccountID) == [paypalID])
        #expect(blocks[card.id]?.splits.map(\.kind) == [.transfer])
        let half = try #require(try halves(store).first)
        #expect(half.movement.accountID == paypalID)
        #expect(half.movement.amount == eur("30.00"))
        #expect(half.movement.transferWith == card.id)
        #expect(try store.pendingEditCount() == 2)  // the card's split, then the half
        #expect(try store.suggestions().isEmpty)
    }

    @Test func noToPayingWithPayPalHidesIt() throws {
        let (store, card, shop) = try storeWithPayPalPurchase()

        try store.dismiss(Suggestion(.funding, shop.id, card.id))

        #expect(try store.suggestions().isEmpty)
        #expect(try halves(store).isEmpty)
        #expect(try store.pendingEditCount() == 1)
    }

    @Test func yesToARefundMatchesItAtOnce() throws {
        let store = try storeWithAccounts()
        let (dinner, back) = dinnerForFour()
        try store.apply(page(2, [dinner, back]))
        let suggestion = Suggestion(.refund, back.id, dinner.splits[0].id)
        #expect(try store.suggestions() == [suggestion])

        try store.accept(suggestion)

        let queued = try store.pendingMutations()
        guard case .replaceSplits(_, let movementID, _, let splits) = queued.first else {
            Issue.record("expected replaceSplits, got \(queued)")
            return
        }
        #expect(queued.count == 1)
        #expect(movementID == back.id)
        #expect(splits.map(\.kind) == [.refund])
        #expect(
            splits[0].allocations == [
                RefundAllocation(expenseSplitID: dinner.splits[0].id, amount: eur("25.00"))
            ])
        #expect(try stored(store, back.id)?.splits == back.splits)  // the server's truth, still
        #expect(try store.movementBlocks().first { $0.id == back.id }?.splits == splits)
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

    @Test func aNoToARefundNamesTheSplitAndReachesTheMac() async throws {
        let server = FakeServer()
        await server.add(bank())
        let (dinner, back) = dinnerForFour()
        await server.arriveFromBank(dinner)
        await server.arriveFromBank(back)
        let phone = try LocalStore.inMemory()
        let mac = try LocalStore.inMemory()
        let phoneEngine = SyncEngine(store: phone, remote: server)
        let macEngine = SyncEngine(store: mac, remote: server)
        try await phoneEngine.sync()
        try await macEngine.sync()
        let suggestion = Suggestion(.refund, back.id, dinner.splits[0].id)
        #expect(try mac.suggestions() == [suggestion])

        try phone.dismiss(suggestion)
        let queued = try phone.pendingMutations()
        try await phoneEngine.sync()
        try await macEngine.sync()

        guard case .dismissSuggestion(_, let no) = queued.first else {
            Issue.record("expected dismissSuggestion, got \(queued)")
            return
        }
        #expect(Set([no.a, no.b]) == [back.id, dinner.splits[0].id])
        #expect(await server.dismissalCount() == 1)
        #expect(try mac.suggestions().isEmpty)
        #expect(try phone.suggestions().isEmpty)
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
