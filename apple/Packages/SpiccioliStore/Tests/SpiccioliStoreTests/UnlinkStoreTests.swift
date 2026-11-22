import Foundation
import SpiccioliCore
import Testing

@testable import SpiccioliStore

/// A store with a top-up of Revolut from the bank, linked with a "yes".
private func storeWithLinkedTopUp() throws -> (LocalStore, out: MovementBlock, into: MovementBlock)
{
    let store = try storeWithAccounts()
    try store.apply(
        ChangePage(
            until: 2, hasMore: false, accounts: [Synced(revolut(), version: 2, deletedAt: nil)]))
    let (out, into) = topUp()
    try store.apply(page(3, [out, into]))
    try store.accept(Suggestion(.transfer, out.id, into.id))
    return (store, out, into)
}

@Suite("Unlinking a transfer in the store")
struct UnlinkStoreTests {
    @Test func bothHalvesShowUnlinkedAtOnceEvenOffline() throws {
        let (store, out, into) = try storeWithLinkedTopUp()

        try store.unlink(into.id)

        let blocks = Dictionary(
            uniqueKeysWithValues: try store.movementBlocks().map { ($0.id, $0) })
        for id in [out.id, into.id] {
            #expect(blocks[id]?.movement.transferWith == nil)
            #expect(blocks[id]?.splits.map(\.kind) == [nil])
            #expect(blocks[id]?.movement.review == .new)
        }
        #expect(try store.suggestions().isEmpty)
    }

    @Test func aMovementThatIsNotLinkedCannotBeUnlinked() throws {
        let (store, out, _) = try storeWithLinkedTopUp()
        try store.unlink(out.id)

        #expect(throws: StoreError.movementNotFound) { try store.unlink(out.id) }
    }
}

@Suite("Unlinking a transfer and the sync")
struct UnlinkSyncTests {
    @Test func anUnlinkReachesTheServerAndTheMac() async throws {
        let server = FakeServer()
        await server.add(bank())
        await server.add(revolut())
        let (out, into) = topUp()
        await server.arriveFromBank(out)
        await server.arriveFromBank(into)
        let phone = try LocalStore.inMemory()
        let mac = try LocalStore.inMemory()
        let phoneEngine = SyncEngine(store: phone, remote: server)
        let macEngine = SyncEngine(store: mac, remote: server)
        try await phoneEngine.sync()
        try phone.accept(Suggestion(.transfer, out.id, into.id))
        try await phoneEngine.sync()

        try phone.unlink(out.id)
        try await phoneEngine.sync()
        try await macEngine.sync()

        #expect(await server.block(out.id)?.movement.transferWith == nil)
        #expect(await server.block(into.id)?.movement.transferWith == nil)
        #expect(await server.block(into.id)?.splits.map(\.kind) == [nil])
        #expect(await server.dismissalCount() == 1)
        #expect(try phone.pendingEditCount() == 0)
        #expect(try phone.suggestions().isEmpty)
        #expect(try mac.suggestions().isEmpty)
    }
}
