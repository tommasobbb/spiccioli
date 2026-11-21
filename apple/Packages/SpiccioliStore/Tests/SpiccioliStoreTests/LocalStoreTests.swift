import Foundation
import SpiccioliCore
import Testing

@testable import SpiccioliStore

// MARK: - Fixtures

func eur(_ amount: String) -> Money {
    try! Money(parsing: amount, currency: "EUR")
}

func split(_ amount: String, kind: SplitKind? = .expense, id: UUID = UUID()) -> Split {
    Split(id: id, amount: eur(amount), kind: kind, classifiedBy: .user)
}

let cashID = UUID()

func cash() -> Synced<Account> {
    Synced(
        Account(
            id: cashID, connectionID: nil, name: "Contanti", type: .cash, feed: .manual,
            currency: "EUR"), version: 1, deletedAt: nil)
}

func coffee(
    id: UUID = UUID(), title: String? = nil, splits: [Split]? = nil, splitsVersion: Int64 = 1
) -> MovementBlock {
    MovementBlock(
        movement: Movement(
            id: id, accountID: cashID, sourceRecordID: nil,
            date: try! CalendarDay(year: 2026, month: 11, day: 20), bookingDate: nil,
            amount: eur("-1.20"), originalAmount: nil, baseAmount: eur("-1.20"),
            counterparty: "Bar", description: "Caffe", title: title, status: .booked,
            origin: .source, review: .new, mergedInto: nil, transferWith: nil,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)),
        splits: splits ?? [split("-1.20", kind: nil)],
        splitsVersion: splitsVersion)
}

func page(_ until: Int64, _ blocks: [MovementBlock], deleted: Bool = false) -> ChangePage {
    ChangePage(
        until: until, hasMore: false, accounts: [cash()],
        movements: blocks.map { Synced($0, version: until, deletedAt: deleted ? Date() : nil) })
}

/// The movement as the server last sent it, without pending edits.
func stored(_ store: LocalStore, _ id: UUID) throws -> MovementBlock? {
    try store.writer.read { db in try MovementBlock.fetchOne(db, id: id) }
}

// MARK: - Applying what the server sends

@Suite("Applying pages from the server")
struct ApplyTests {
    @Test func aPageIsStoredAndItsVersionRemembered() throws {
        let store = try LocalStore.inMemory()
        let block = coffee()

        try store.apply(page(3, [block]))

        #expect(try store.movementBlocks() == [block])
        #expect(try store.accounts().map(\.name) == ["Contanti"])
        #expect(try store.lastVersion() == 3)
    }

    @Test func amountsComeBackExact() throws {
        let store = try LocalStore.inMemory()
        let block = coffee(splits: [split("-0.10"), split("-1.10")])

        try store.apply(page(1, [block]))

        #expect(
            try store.movementBlocks().first?.splits.map(\.amount) == [eur("-0.1"), eur("-1.1")])
    }

    @Test func aNewerBlockReplacesAllTheSplits() throws {
        let store = try LocalStore.inMemory()
        let id = UUID()
        try store.apply(page(1, [coffee(id: id)]))

        try store.apply(page(2, [coffee(id: id, splits: [split("-1.00"), split("-0.20")])]))

        #expect(try store.movementBlocks().first?.splits.count == 2)
    }

    @Test func deletedRowsAreRemovedWithTheirSplits() throws {
        let store = try LocalStore.inMemory()
        let block = coffee()
        try store.apply(page(1, [block]))

        try store.apply(page(2, [block], deleted: true))

        #expect(try store.movementBlocks().isEmpty)
        let splits = try store.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM splits")
        }
        #expect(splits == 0)
    }

    @Test func theFileStoreKeepsItsDataWhenReopened() throws {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID()).sqlite").path
        let block = coffee()
        try LocalStore(path: path).apply(page(1, [block]))

        #expect(try LocalStore(path: path).movementBlocks() == [block])
    }
}

// MARK: - Editing on the device

@Suite("Editing offline")
struct EditTests {
    @Test func anEditShowsAtOnceAndWaitsForTheServer() throws {
        let store = try LocalStore.inMemory()
        let block = coffee()
        try store.apply(page(1, [block]))

        try store.setTitle("Colazione", movementID: block.id)
        try store.setReview(.seen, movementID: block.id)

        let visible = try #require(try store.movementBlocks().first)
        #expect(visible.movement.title == "Colazione")
        #expect(visible.movement.review == .seen)
        #expect(try stored(store, block.id)?.movement.title == nil)
        #expect(try store.pendingEditCount() == 2)
    }

    @Test func aNewerEditReplacesTheOlderOne() throws {
        let store = try LocalStore.inMemory()
        let block = coffee()
        try store.apply(page(1, [block]))

        try store.setTitle("Colazione", movementID: block.id)
        try store.setTitle("Brunch", movementID: block.id)

        #expect(try store.pendingEditCount() == 1)
        #expect(try store.movementBlocks().first?.movement.title == "Brunch")
    }

    @Test func aPullDoesNotHideAPendingEdit() throws {
        let store = try LocalStore.inMemory()
        let block = coffee()
        try store.apply(page(1, [block]))
        try store.setTitle("Colazione", movementID: block.id)

        try store.apply(page(2, [coffee(id: block.id, title: "From the Mac")]))

        #expect(try store.movementBlocks().first?.movement.title == "Colazione")
    }

    @Test func splitsThatDoNotAddUpAreRefused() throws {
        let store = try LocalStore.inMemory()
        let block = coffee()
        try store.apply(page(1, [block]))

        #expect(throws: StoreError.invalidSplits(.doNotAddUp)) {
            try store.replaceSplits([split("-1.00")], movementID: block.id)
        }
        #expect(try store.pendingEditCount() == 0)
    }

    @Test func editingAnUnknownMovementFails() throws {
        let store = try LocalStore.inMemory()

        #expect(throws: StoreError.movementNotFound) {
            try store.setTitle("x", movementID: UUID())
        }
    }

    @Test func aSecondSplitEditKeepsTheBaseOfTheFirst() throws {
        let store = try LocalStore.inMemory()
        let block = coffee(splitsVersion: 4)
        try store.apply(page(4, [block]))
        try store.replaceSplits([split("-1.00"), split("-0.20")], movementID: block.id)
        try store.apply(page(5, [coffee(id: block.id, splitsVersion: 5)]))  // another device

        try store.replaceSplits([split("-1.20")], movementID: block.id)

        let pending = try store.pendingMutations()
        guard case .replaceSplits(_, _, let base, let splits) = pending.first else {
            Issue.record("expected one split block in the outbox")
            return
        }
        #expect(pending.count == 1)
        #expect(base == 4)  // built on our own edit of block 4: the server must decide
        #expect(splits.map(\.amount) == [eur("-1.20")])
    }

    @Test func updatesArriveAfterAnEdit() async throws {
        let store = try LocalStore.inMemory()
        let block = coffee()
        try store.apply(page(1, [block]))
        var updates = store.movementBlockUpdates().makeAsyncIterator()

        let first = try await updates.next()
        try store.setTitle("Colazione", movementID: block.id)
        let second = try await updates.next()

        #expect(first?.first?.movement.title == nil)
        #expect(second?.first?.movement.title == "Colazione")
    }
}

// MARK: - What the server answered

@Suite("Acknowledging the server's answers")
struct AcknowledgeTests {
    @Test func anAppliedEditBecomesTheServersData() throws {
        let store = try LocalStore.inMemory()
        let block = coffee()
        try store.apply(page(1, [block]))
        try store.replaceSplits([split("-1.00"), split("-0.20")], movementID: block.id)
        let pushed = try store.pendingMutations()

        try store.acknowledge(
            pushed: pushed,
            results: [MutationResult(id: pushed[0].id, outcome: .applied, splitsVersion: 7)])

        let saved = try #require(try stored(store, block.id))
        #expect(saved.splits.count == 2)
        #expect(saved.splitsVersion == 7)
        #expect(try store.pendingEditCount() == 0)
    }

    @Test func anEditMadeDuringThePushIsRebased() throws {
        let store = try LocalStore.inMemory()
        let block = coffee()
        try store.apply(page(1, [block]))
        try store.replaceSplits([split("-1.00"), split("-0.20")], movementID: block.id)
        let pushed = try store.pendingMutations()
        try store.replaceSplits([split("-1.20")], movementID: block.id)  // while pushing

        try store.acknowledge(
            pushed: pushed,
            results: [MutationResult(id: pushed[0].id, outcome: .applied, splitsVersion: 7)])

        guard case .replaceSplits(_, _, let base, _) = try store.pendingMutations().first else {
            Issue.record("the later edit should still be pending")
            return
        }
        #expect(base == 7)
    }

    @Test func aConflictDropsTheEditAndTheServerValueShowsAgain() throws {
        let store = try LocalStore.inMemory()
        let block = coffee()
        try store.apply(page(1, [block]))
        try store.replaceSplits([split("-1.00"), split("-0.20")], movementID: block.id)
        let pushed = try store.pendingMutations()

        try store.acknowledge(
            pushed: pushed, results: [MutationResult(id: pushed[0].id, outcome: .conflict)])

        #expect(try store.movementBlocks() == [block])
        #expect(try store.pendingEditCount() == 0)
    }
}
