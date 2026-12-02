import Foundation
import SpiccioliCore
import Testing

@testable import SpiccioliStore

// MARK: - Fixtures

/// Runs `edit` and says what it changed, as the app does before showing "Annulla".
private func change(
    of ids: Set<UUID>, in store: LocalStore, ruleID: UUID? = nil, _ edit: () throws -> Void
) throws -> MeaningChange {
    let before = try store.movementBlocks()
    try edit()
    try store.applyAutomations()
    return try #require(
        MeaningChange(of: ids, before: before, after: try store.movementBlocks(), ruleID: ruleID))
}

private func block(_ id: UUID, in store: LocalStore) throws -> MovementBlock {
    try #require(try store.movementBlocks().first { $0.id == id })
}

/// A new coffee a rule (not sure) says is an expense, already on the device and the server.
private func syncedCoffee(
    server: FakeServer
) async throws -> (LocalStore, SyncEngine, MovementBlock) {
    let seeded = await server.seed(newCoffee())
    let store = try LocalStore.inMemory()
    let engine = SyncEngine(store: store, remote: server)
    try store.saveRule(rule("bar"))
    try await engine.sync()
    let ruled = try block(seeded.id, in: store)
    #expect(ruled.splits.map(\.classifiedBy) == [.auto])
    return (store, engine, ruled)
}

// MARK: - Tests

@Suite("Undoing a confirm or a category")
struct UndoMeaningTests {
    @Test func aConfirmIsTakenBackOffline() throws {
        let store = try LocalStore.inMemory()
        let coffee = newCoffee()
        try store.apply(page(2, [coffee]))
        try store.saveRule(rule("bar"))
        try store.applyRules()
        let ruled = try block(coffee.id, in: store)
        let confirmed = try change(of: [coffee.id], in: store) {
            try store.confirm(movementID: coffee.id)
        }

        try store.undo(confirmed)

        let back = try block(coffee.id, in: store)
        #expect(back.movement.review == .new)
        #expect(back.splits == ruled.splits)
    }

    @Test func aConfirmIsTakenBackAfterASync() async throws {
        let server = FakeServer()
        let (store, engine, ruled) = try await syncedCoffee(server: server)
        let confirmed = try change(of: [ruled.id], in: store) {
            try store.confirm(movementID: ruled.id)
        }
        try await engine.sync()
        #expect(await server.block(ruled.id)?.movement.review == .seen)

        try store.undo(confirmed)
        let report = try await engine.sync()

        #expect(report.dropped == 0)
        let onServer = try #require(await server.block(ruled.id))
        #expect(onServer.movement.review == .new)
        #expect(onServer.splits == ruled.splits)
        #expect(try block(ruled.id, in: store) == onServer)
    }

    @Test func confirmAllIsTakenBackWhole() throws {
        let store = try LocalStore.inMemory()
        let (one, two) = (newCoffee(), newCoffee())
        try store.apply(page(2, [one, two]))
        let confirmed = try change(of: [one.id, two.id], in: store) {
            try store.confirmAll(movementIDs: [one.id, two.id])
        }

        try store.undo(confirmed)

        #expect(try store.movementBlocks().map(\.movement.review) == [.new, .new])
    }

    @Test func aCategoryIsTakenBackWithThePushInFlight() throws {
        let store = try LocalStore.inMemory()
        let coffee = newCoffee()
        try store.apply(page(1, [coffee]))
        let classified = try change(of: [coffee.id], in: store) {
            try store.replaceSplits(
                try coffee.classified(as: .expense, category: nil), movementID: coffee.id)
        }
        let pushed = try store.pendingMutations()

        try store.undo(classified)  // while the first edit is on its way
        try store.acknowledge(
            pushed: pushed,
            results: [MutationResult(id: pushed[0].id, outcome: .applied, splitsVersion: 7)])

        #expect(try block(coffee.id, in: store).splits == coffee.splits)
        guard case .replaceSplits(_, _, let base, let splits) = try store.pendingMutations().first
        else {
            Issue.record("the undo should still be pending")
            return
        }
        #expect(base == 7)
        #expect(splits == coffee.splits)
    }

    /// Known limit, as for any edit: the server took the first edit but the device cannot know,
    /// so the undo is built on an old block and refused, never applied by halves unseen.
    @Test func afterALostAnswerTheUndoIsAConflictAndSaysSo() async throws {
        let server = FakeServer()
        let seeded = await server.seed(newCoffee())
        let store = try LocalStore.inMemory()
        let engine = SyncEngine(store: store, remote: server)
        try await engine.sync()
        let classified = try change(of: [seeded.id], in: store) {
            try store.replaceSplits(
                try seeded.classified(as: .expense, category: nil), movementID: seeded.id)
        }
        await server.loseTheNextResponse()
        await #expect(throws: URLError.self) { try await engine.sync() }

        try store.undo(classified)
        let report = try await engine.sync()

        #expect(report == SyncReport(applied: 0, dropped: 1))
        #expect(try block(seeded.id, in: store).splits.map(\.kind) == [.expense])
    }

    @Test func aMovementChangedSinceIsLeftAsItIs() throws {
        let store = try LocalStore.inMemory()
        let coffee = newCoffee()
        try store.apply(page(2, [coffee]))
        let confirmed = try change(of: [coffee.id], in: store) {
            try store.confirm(movementID: coffee.id)
        }
        let later = try coffee.classified(as: .income, category: nil)
        try store.replaceSplits(later, movementID: coffee.id)

        #expect(throws: StoreError.changedSince) { try store.undo(confirmed) }
        #expect(try block(coffee.id, in: store).splits == later)
    }

    @Test func rememberIsTakenBackWithItsRuleAndWhatItSwept() throws {
        let store = try LocalStore.inMemory()
        let (mine, other) = (newCoffee(), newCoffee())
        try store.apply(page(2, [mine, other]))
        let bar = rule("bar")
        let remembered = try change(of: [mine.id], in: store, ruleID: bar.id) {
            try store.replaceSplits(
                try mine.classified(as: .expense, category: nil), movementID: mine.id)
            try store.setReview(.seen, movementID: mine.id)
            try store.saveRule(bar)
        }
        #expect(try block(other.id, in: store).splits.map(\.kind) == [.expense])

        try store.undo(remembered)
        try store.applyAutomations()

        #expect(try store.rules().isEmpty)
        #expect(try block(mine.id, in: store).splits == mine.splits)
        #expect(try block(mine.id, in: store).movement.review == .new)
        #expect(try block(other.id, in: store).splits == other.splits)
    }

    @Test func aTypedMovementToLookAtAgainGoesBackToTheInbox() throws {
        let store = try storeWithAccounts()
        var coffee = typedCoffee()
        coffee.movement.review = .needsReview
        try store.apply(page(2, [coffee]))
        let confirmed = try change(of: [coffee.id], in: store) {
            try store.confirm(movementID: coffee.id)
        }

        try store.undo(confirmed)

        #expect(try block(coffee.id, in: store).movement.review == .needsReview)
    }

    @Test func becomingATransferIsTakenBackWithItsHalf() throws {
        let (store, withdrawal) = try storeWithWithdrawal()
        let moved = try change(of: [withdrawal.id], in: store) {
            try store.replaceSplits(
                try withdrawal.classified(
                    as: .transfer, category: nil, transferAccountID: cashID),
                movementID: withdrawal.id)
        }
        #expect(try halves(store).count == 1)

        try store.undo(moved)

        #expect(try halves(store).isEmpty)
        #expect(try block(withdrawal.id, in: store).splits == withdrawal.splits)
    }
}

@Suite("Deletions held for Annulla")
struct HeldDeletionTests {
    /// A typed coffee on the device and on the server.
    private func syncedTyped() async throws -> (
        FakeServer, LocalStore, SyncEngine, MovementBlock
    ) {
        let server = FakeServer()
        let store = try LocalStore.inMemory()
        let engine = SyncEngine(store: store, remote: server)
        try await engine.sync()
        let coffee = typedCoffee()
        try store.saveTypedMovement(coffee)
        try await engine.sync()
        return (server, store, engine, coffee)
    }

    @Test func aHeldDeletionDoesNotGoOutUntilReleased() async throws {
        let (server, store, engine, coffee) = try await syncedTyped()

        let held = try store.deleteTypedMovement(id: coffee.id)
        try await engine.sync()

        #expect(try store.movementBlocks().isEmpty)
        #expect(await server.synced(coffee.id)?.deletedAt == nil)

        store.release(held)
        try await engine.sync()

        #expect(await server.synced(coffee.id)?.deletedAt != nil)
        #expect(try store.pendingEditCount() == 0)
        #expect(try store.movementBlocks().isEmpty)
    }

    @Test func itIsTakenBackEvenAfterASync() async throws {
        let (server, store, engine, coffee) = try await syncedTyped()
        let held = try store.deleteTypedMovement(id: coffee.id)
        try await engine.sync()

        try store.takeBack(held)
        try await engine.sync()

        #expect(try store.movementBlocks().map(\.id) == [coffee.id])
        #expect(await server.synced(coffee.id)?.deletedAt == nil)
        #expect(try store.pendingEditCount() == 0)
    }

    @Test func oneNeverSentIsTakenBackOffline() throws {
        let store = try storeWithAccounts()
        let coffee = typedCoffee()
        try store.saveTypedMovement(coffee)
        let held = try store.deleteTypedMovement(id: coffee.id)

        try store.takeBack(held)

        #expect(try store.movementBlocks().map(\.id) == [coffee.id])
        #expect(try store.pendingMutations().count == 1)
    }

    @Test func oneDeletedWhileItsCreationIsOnItsWayStaysDeleted() throws {
        let store = try storeWithAccounts()
        let coffee = typedCoffee()
        try store.saveTypedMovement(coffee)
        let pushed = try store.pendingMutations()

        let held = try store.deleteTypedMovement(id: coffee.id)
        try store.acknowledge(
            pushed: pushed, results: [MutationResult(id: pushed[0].id, outcome: .applied)])
        store.release(held)

        #expect(try store.movementBlocks().isEmpty)
        #expect(try store.pendingMutations().map(\.target) == [.movement(coffee.id)])
    }

    @Test func aGeneratedHalfGoesAndComesBackWithItsMovement() throws {
        let store = try storeWithAccounts()
        let box = Account(
            id: UUID(), connectionID: nil, name: "Salvadanaio", type: .cash, feed: .manual,
            currency: "EUR")
        try store.apply(
            ChangePage(
                until: 2, hasMore: false,
                accounts: [Synced(box, version: 2, deletedAt: nil)]))
        var coffee = typedCoffee()
        coffee.splits[0].kind = .transfer
        coffee.splits[0].transferAccountID = box.id
        try store.saveTypedMovement(coffee)
        let half = try #require(try halves(store).first)

        let held = try store.deleteTypedMovement(id: coffee.id)
        #expect(try store.movementBlocks().isEmpty)
        try store.takeBack(held)

        #expect(Set(try store.movementBlocks().map(\.id)) == [coffee.id, half.id])
    }

    @Test func aGeneratedHalfTheServerKnowsIsHeldToo() throws {
        let store = try storeWithAccounts()
        let box = Account(
            id: UUID(), connectionID: nil, name: "Salvadanaio", type: .cash, feed: .manual,
            currency: "EUR")
        try store.apply(
            ChangePage(
                until: 2, hasMore: false, accounts: [Synced(box, version: 2, deletedAt: nil)]))
        var coffee = typedCoffee()
        coffee.splits[0].kind = .transfer
        coffee.splits[0].transferAccountID = box.id
        try store.saveTypedMovement(coffee)
        let pushed = try store.pendingMutations()
        try store.acknowledge(
            pushed: pushed, results: pushed.map { MutationResult(id: $0.id, outcome: .applied) })

        let held = try store.deleteTypedMovement(id: coffee.id)

        #expect(try store.movementBlocks().isEmpty)
        #expect(try store.pendingMutations().isEmpty)
        try store.takeBack(held)
        #expect(try store.movementBlocks().count == 2)
        #expect(try store.pendingEditCount() == 0)
    }

    @Test func anEventComesBackOnItsSplits() throws {
        let store = try LocalStore.inMemory()
        let trip = Event(
            id: UUID.v7(), name: "Lisbona", startDate: nil, endDate: nil, archivedAt: nil)
        var block = coffee()
        block.splits[0].kind = .expense
        block.splits[0].eventID = trip.id
        try store.apply(
            ChangePage(
                until: 1, hasMore: false, accounts: [cash()],
                events: [Synced(trip, version: 1, deletedAt: nil)],
                movements: [Synced(block, version: 1, deletedAt: nil)]))

        let held = try store.deleteEvent(id: trip.id)
        #expect(try store.pendingMutations().isEmpty)
        #expect(try store.movementBlocks()[0].splits[0].eventID == nil)
        try store.takeBack(held)

        #expect(try store.events().map(\.id) == [trip.id])
        #expect(try store.movementBlocks()[0].splits[0].eventID == trip.id)
    }

    @Test func aRuleComesBack() throws {
        let store = try LocalStore.inMemory()
        let bar = rule()
        try store.apply(
            ChangePage(until: 1, hasMore: false, rules: [Synced(bar, version: 1, deletedAt: nil)]))

        let held = try store.deleteRule(id: bar.id)
        #expect(try store.pendingMutations().isEmpty)
        try store.takeBack(held)

        #expect(try store.rules().map(\.id) == [bar.id])
        #expect(try store.pendingEditCount() == 0)
    }
}
