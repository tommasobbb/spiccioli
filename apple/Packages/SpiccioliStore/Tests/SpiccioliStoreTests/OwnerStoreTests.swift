import Foundation
import Testing

@testable import SpiccioliStore

@Suite("The store's owner")
struct OwnerStoreTests {
    /// A store with one movement from the server and one edit waiting in the outbox.
    private func storeWithData() throws -> (LocalStore, UUID) {
        let store = try LocalStore.inMemory()
        let block = coffee()
        try store.apply(page(3, [block]))
        try store.setTitle("Caffè", movementID: block.movement.id)
        return (store, block.movement.id)
    }

    @Test func aStoreFromBeforeOwnersKeepsItsDataAtTheFirstSignIn() throws {
        let (store, _) = try storeWithData()
        let owner = UUID()

        #expect(try store.prepare(forOwner: owner) == false)

        #expect(try store.owner() == owner)
        #expect(try store.movementBlocks().count == 1)
        #expect(try store.pendingEditCount() == 1)
        #expect(try store.lastVersion() == 3)
    }

    @Test func theSameOwnerAgainKeepsEverything() throws {
        let (store, _) = try storeWithData()
        let owner = UUID()
        try store.prepare(forOwner: owner)

        #expect(try store.prepare(forOwner: owner) == false)

        #expect(try store.movementBlocks().count == 1)
        #expect(try store.pendingEditCount() == 1)
    }

    @Test func anotherOwnerEmptiesTheStoreAndSyncsFromZero() throws {
        let (store, _) = try storeWithData()
        try store.prepare(forOwner: UUID())
        let other = UUID()

        #expect(try store.prepare(forOwner: other) == true)

        #expect(try store.owner() == other)
        #expect(try store.movementBlocks().isEmpty)
        #expect(try store.accounts().isEmpty)
        #expect(try store.pendingEditCount() == 0)  // the other user's edits never go up
        #expect(try store.lastVersion() == 0)
    }
}
