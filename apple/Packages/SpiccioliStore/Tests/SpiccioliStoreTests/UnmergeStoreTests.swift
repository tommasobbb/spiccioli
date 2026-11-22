import Foundation
import SpiccioliCore
import Testing

@testable import SpiccioliStore

@Suite("Separating a merge in the store")
struct UnmergeStoreTests {
    @Test func bothComeBackAtOnceAndTheBanksRowGoesToTheInbox() throws {
        let (store, typed, fromBank) = try storeWithDinner()
        try store.accept(Suggestion(.merge, typed.id, fromBank.id))
        #expect(try store.movementBlocks().map(\.id) == [typed.id])

        try store.unmerge(typed.id)

        let blocks = Dictionary(
            uniqueKeysWithValues: try store.movementBlocks().map { ($0.id, $0) })
        #expect(blocks.count == 2)
        #expect(blocks[typed.id]?.movement.amount == eur("-30.00"))
        #expect(blocks[typed.id]?.splits.map(\.amount) == [eur("-30.00")])
        #expect(blocks[typed.id]?.splits.map(\.classifiedBy) == [.user])
        #expect(blocks[typed.id]?.movement.merge == nil)
        #expect(blocks[fromBank.id]?.movement.amount == eur("-33.00"))
        #expect(blocks[fromBank.id]?.splits.map(\.kind) == [nil])
        #expect(blocks[fromBank.id]?.movement.review == .new)
        #expect(try store.suggestions().isEmpty)  // separating is a no
        #expect(try store.applyAutomations() == 0)  // and nothing merges them again
    }

    @Test func aMovementNothingWasMergedIntoCannotBeSeparated() throws {
        let (store, typed, _) = try storeWithDinner()

        #expect(throws: StoreError.self) { try store.unmerge(typed.id) }
    }

    @Test func theSeparationReachesTheServerAndStays() async throws {
        let server = FakeServer()
        await server.add(bank())
        let phone = try LocalStore.inMemory()
        let engine = SyncEngine(store: phone, remote: server)
        try await engine.sync()
        let mine = typedCoffee("-30.00", on: bank(), day: 20)
        try phone.saveTypedMovement(mine)
        try await engine.sync()
        let row = await server.arriveFromBank(bankCoffee("-30.00", day: 21, now: Date() + 60))
        try await engine.sync()  // merges on its own
        try await engine.sync()
        #expect(try phone.movementBlocks().first?.movement.merge?.mergedID == row.id)

        try phone.unmerge(mine.id)
        try await engine.sync()
        try await engine.sync()

        #expect(await server.synced(row.id)?.deletedAt == nil)
        #expect(await server.block(row.id)?.movement.review == .new)
        #expect(await server.dismissalCount() == 1)
        #expect(Set(try phone.movementBlocks().map(\.id)) == [mine.id, row.id])
        #expect(try phone.pendingEditCount() == 0)
    }
}
