import Foundation
import SpiccioliCore
import Testing

@testable import SpiccioliStore

@Suite("Confirming from the Inbox in the store")
struct InboxStoreTests {
    /// A coffee from the bank that a rule (not sure) classified as an expense.
    private func storeWithRuledCoffee() throws -> (LocalStore, MovementBlock) {
        let store = try LocalStore.inMemory()
        let coffee = newCoffee()
        try store.apply(page(2, [coffee]))
        try store.saveRule(rule("bar"))
        try store.applyRules()
        let ruled = try #require(try store.movementBlocks().first)
        #expect(ruled.splits.map(\.classifiedBy) == [.auto])
        #expect(ruled.movement.review == .new)
        return (store, ruled)
    }

    @Test func confirmMakesItSeenAndMineAtOnce() throws {
        let (store, coffee) = try storeWithRuledCoffee()

        try store.confirm(movementID: coffee.id)

        let confirmed = try #require(try store.movementBlocks().first)
        #expect(confirmed.movement.review == .seen)
        #expect(confirmed.splits.map(\.classifiedBy) == [.user])
        #expect(confirmed.splits.map(\.kind) == [.expense])
        #expect(Inbox.movements(in: try store.movementBlocks()).isEmpty)
    }

    @Test func rulesLeaveAConfirmedMovementAlone() throws {
        let (store, coffee) = try storeWithRuledCoffee()
        try store.confirm(movementID: coffee.id)

        try store.saveRule(rule("bar", position: -1, kind: .income))

        #expect(try store.applyAutomations() == 0)
        #expect(try store.movementBlocks().first?.splits.map(\.kind) == [.expense])
    }

    @Test func aMovementStillToClassifyOnlyBecomesSeen() throws {
        let store = try LocalStore.inMemory()
        let coffee = newCoffee()
        try store.apply(page(2, [coffee]))

        try store.confirm(movementID: coffee.id)

        let seen = try #require(try store.movementBlocks().first)
        #expect(seen.movement.review == .seen)
        #expect(seen.splits.map(\.classifiedBy) == [.auto])
        #expect(try store.pendingEditCount() == 1)
    }

    @Test func anUnknownMovementIsRefused() throws {
        let store = try LocalStore.inMemory()
        #expect(throws: StoreError.movementNotFound) {
            try store.confirm(movementID: UUID())
        }
    }
}
