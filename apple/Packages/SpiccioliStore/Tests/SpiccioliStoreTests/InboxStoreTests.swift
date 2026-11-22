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

    @Test func confirmAllMakesEveryMovementSeenOffline() throws {
        let (store, ruled) = try storeWithRuledCoffee()
        let unclassified = newCoffee()
        try store.apply(page(3, [unclassified]))

        try store.confirmAll(movementIDs: [ruled.id, unclassified.id])

        let blocks = try store.movementBlocks()
        #expect(blocks.map(\.movement.review) == [.seen, .seen])
        #expect(blocks.first { $0.id == ruled.id }?.splits.map(\.classifiedBy) == [.user])
        #expect(blocks.first { $0.id == unclassified.id }?.splits.map(\.classifiedBy) == [.auto])
        #expect(Inbox.movements(in: blocks).isEmpty)
    }

    @Test func confirmAllQueuesOneSeenPerMovementAndTheSplitsARuleGave() throws {
        let (store, ruled) = try storeWithRuledCoffee()
        let unclassified = newCoffee()
        try store.apply(page(3, [unclassified]))

        try store.confirmAll(movementIDs: [ruled.id, unclassified.id])

        // The outbox keeps one edit of each kind per movement: the rule's splits are replaced.
        let queued = try store.pendingMutations()
        let seen = queued.compactMap { mutation -> UUID? in
            guard case .setReview(_, let id, .seen) = mutation else { return nil }
            return id
        }
        let splits = queued.compactMap { mutation -> (UUID, [ClassifiedBy])? in
            guard case .replaceSplits(_, let id, _, let splits) = mutation else { return nil }
            return (id, splits.map(\.classifiedBy))
        }
        #expect(Set(seen) == [ruled.id, unclassified.id])
        #expect(seen.count == 2)
        #expect(splits.map(\.0) == [ruled.id])
        #expect(splits.map(\.1) == [[.user]])
    }

    @Test func confirmAllWorksOnATypedMovementToo() throws {
        let store = try storeWithAccounts()
        var typed = typedCoffee()
        typed.movement.review = .new
        try store.saveTypedMovement(typed)

        try store.confirmAll(movementIDs: [typed.id])

        let confirmed = try #require(try store.movementBlocks().first)
        #expect(confirmed.movement.review == .seen)
        #expect(confirmed.splits.map(\.classifiedBy) == [.user])
    }

    @Test func confirmAllWithAnUnknownMovementConfirmsNothing() throws {
        let (store, ruled) = try storeWithRuledCoffee()
        let before = try store.pendingEditCount()

        #expect(throws: StoreError.movementNotFound) {
            try store.confirmAll(movementIDs: [ruled.id, UUID()])
        }

        #expect(try store.pendingEditCount() == before)
        #expect(try store.movementBlocks().first?.movement.review == .new)
    }
}
