import Foundation
import GRDB
import SpiccioliCore
import Testing

@testable import SpiccioliStore

// Foundation also brings the Objective-C runtime's `Category`: a name declared in this module
// wins over the imports.
typealias Category = SpiccioliCore.Category

// MARK: - Fixtures

func category(
    _ name: String? = "Pizza", kind: CategoryKind = .expense, parent: UUID? = nil,
    key: String? = nil, position: Int = 0, id: UUID = UUID()
) -> Category {
    Category(
        id: id, parentID: parent, kind: kind, key: key, name: name, position: position,
        archivedAt: nil)
}

func categoryPage(_ until: Int64, _ categories: [Category], deleted: Bool = false) -> ChangePage {
    ChangePage(
        until: until, hasMore: false,
        categories: categories.map { Synced($0, version: until, deletedAt: deleted ? Date() : nil) }
    )
}

/// A store with a movement, eating out and salary as the server sent them.
private func storeWithDefaults() throws -> (LocalStore, MovementBlock, Category, Category) {
    let store = try LocalStore.inMemory()
    let block = coffee()
    let eatingOut = category(nil, key: "eating_out")
    let salary = category(nil, kind: .income, key: "salary", position: 1)
    try store.apply(page(1, [block]))
    try store.apply(categoryPage(2, [eatingOut, salary]))
    return (store, block, eatingOut, salary)
}

// MARK: - Tests

@Suite("Categories in the store")
struct CategoryStoreTests {
    @Test func categoriesFromTheServerAreStoredAndDeletedOnesRemoved() throws {
        let store = try LocalStore.inMemory()
        let groceries = category(nil, key: "groceries")
        let gifts = category(nil, key: "gifts", position: 1)
        try store.apply(categoryPage(1, [groceries, gifts]))

        try store.apply(categoryPage(2, [gifts], deleted: true))

        #expect(try store.categories() == [groceries])
        #expect(try store.lastVersion() == 2)
    }

    @Test func aChosenLookIsStoredAndShownBeforeItIsSent() throws {
        let (store, _, eatingOut, _) = try storeWithDefaults()
        var chosen = eatingOut
        chosen.symbol = "wineglass"
        chosen.color = "rose"

        try store.updateCategory(chosen)
        let shown = try store.categories().first { $0.id == eatingOut.id }
        try store.apply(categoryPage(3, [chosen]))  // the server took it
        let stored = try store.categories().first { $0.id == eatingOut.id }

        #expect(shown?.symbol == "wineglass")
        #expect(shown?.color == "rose")
        #expect(stored == chosen)
    }

    @Test func aNewCategoryShowsAtOnceAfterItsSiblings() throws {
        let (store, _, eatingOut, _) = try storeWithDefaults()
        let sushi = try store.createCategory(name: "Sushi", kind: .expense, parentID: eatingOut.id)

        let pizza = try store.createCategory(
            name: "  Pizza ", kind: .expense, parentID: eatingOut.id)

        #expect(pizza.name == "Pizza")
        #expect((sushi.position, pizza.position) == (0, 1))
        #expect(try store.categories().contains(pizza))
        #expect(try store.pendingEditCount() == 2)
    }

    @Test func theTreeRulesAreCheckedBeforeQueueing() throws {
        let (store, _, eatingOut, salary) = try storeWithDefaults()
        let pizza = try store.createCategory(name: "Pizza", kind: .expense, parentID: eatingOut.id)

        #expect(throws: StoreError.invalidCategory(.nameRequired)) {
            try store.createCategory(name: " ", kind: .expense, parentID: nil)
        }
        #expect(throws: StoreError.invalidCategory(.tooDeep)) {
            try store.createCategory(name: "Margherita", kind: .expense, parentID: pizza.id)
        }
        #expect(throws: StoreError.invalidCategory(.kindMismatchParent)) {
            try store.createCategory(name: "Bonus", kind: .expense, parentID: salary.id)
        }
        #expect(try store.pendingEditCount() == 1)
    }

    @Test func aNewerEditOfACategoryReplacesTheOlderOne() throws {
        let (store, _, eatingOut, _) = try storeWithDefaults()
        var renamed = eatingOut

        renamed.name = "Fuori"
        try store.updateCategory(renamed)
        renamed.name = "Ristoranti"
        renamed.archivedAt = Date()
        try store.updateCategory(renamed)

        #expect(try store.pendingEditCount() == 1)
        let visible = try #require(try store.categories().first { $0.id == eatingOut.id })
        #expect(visible.name == "Ristoranti")
        #expect(visible.isArchived)
        #expect(
            try store.writer.read(Category.fetchAll).first { $0.id == eatingOut.id }?.name == nil)
    }

    @Test func reorderedCategoriesAreSavedTogether() throws {
        let (store, _, eatingOut, salary) = try storeWithDefaults()
        var first = eatingOut
        first.position = 3
        var second = salary
        second.position = 0

        try store.updateCategories([first, second])

        #expect(try store.pendingEditCount() == 2)
        let positions = try store.categories().map { ($0.id, $0.position) }
        #expect(positions.contains { $0 == (eatingOut.id, 3) })
        #expect(positions.contains { $0 == (salary.id, 0) })
    }

    @Test func aBatchWithAnUnknownCategorySavesNothing() throws {
        let (store, _, eatingOut, _) = try storeWithDefaults()
        var moved = eatingOut
        moved.position = 3

        #expect(throws: StoreError.categoryNotFound) {
            try store.updateCategories([moved, category()])
        }
        #expect(try store.pendingEditCount() == 0)
    }

    @Test func updatingAnUnknownCategoryFails() throws {
        let store = try LocalStore.inMemory()

        #expect(throws: StoreError.categoryNotFound) { try store.updateCategory(category()) }
    }

    @Test func aMovementIsClassifiedWithACategoryCreatedOffline() throws {
        let (store, block, eatingOut, _) = try storeWithDefaults()
        let pizza = try store.createCategory(name: "Pizza", kind: .expense, parentID: eatingOut.id)

        try store.replaceSplits(
            try block.classified(as: .expense, category: pizza), movementID: block.id)

        let split = try #require(try store.movementBlocks().first?.splits.first)
        #expect(split.categoryID == pizza.id)
        #expect(split.classifiedBy == .user)
    }

    @Test func aSplitNeedsAKnownCategoryOfTheRightKind() throws {
        let (store, block, _, salary) = try storeWithDefaults()
        var unknown = split("-1.20")
        unknown.categoryID = UUID()
        var wrong = split("-1.20")
        wrong.categoryID = salary.id

        #expect(throws: StoreError.categoryNotFound) {
            try store.replaceSplits([unknown], movementID: block.id)
        }
        #expect(throws: StoreError.invalidClassification(.categoryDoesNotFitKind)) {
            try store.replaceSplits([wrong], movementID: block.id)
        }
    }

    @Test func splitCategoriesSurviveTheTable() throws {
        let store = try LocalStore.inMemory()
        var classified = split("-1.20")
        classified.categoryID = UUID()
        let block = coffee(splits: [classified])

        try store.apply(page(1, [block]))

        #expect(try stored(store, block.id)?.splits.first?.categoryID == classified.categoryID)
    }

    @Test func anAppliedCategoryBecomesTheServersDataAndARejectedOneDisappears() throws {
        let (store, _, eatingOut, _) = try storeWithDefaults()
        let pizza = try store.createCategory(name: "Pizza", kind: .expense, parentID: eatingOut.id)
        let sushi = try store.createCategory(name: "Sushi", kind: .expense, parentID: eatingOut.id)
        let pushed = try store.pendingMutations()

        try store.acknowledge(
            pushed: pushed,
            results: [
                MutationResult(id: pushed[0].id, outcome: .applied),
                MutationResult(id: pushed[1].id, outcome: .rejected, rejection: "too_deep"),
            ])

        let saved = try store.writer.read(Category.fetchAll)
        #expect(saved.contains(pizza))
        #expect(try !store.categories().contains(sushi))
        #expect(try store.pendingEditCount() == 0)
    }

    @Test func updatesArriveAfterACategoryEdit() async throws {
        let (store, _, _, _) = try storeWithDefaults()
        var updates = store.categoryUpdates().makeAsyncIterator()

        let first = try await updates.next()
        try store.createCategory(name: "Viaggi", kind: .expense, parentID: nil)
        let second = try await updates.next()

        #expect(first?.count == 2)
        #expect(second?.count == 3)
    }

    @Test func anEditWaitingBeforeTheUpgradeSurvivesIt() throws {
        let queue = try DatabaseQueue()
        try Schema.migrator.migrate(queue, upTo: "v1")
        let movementID = UUID()
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO outbox (id, movement_id, kind, payload)
                    VALUES (?, ?, 'set_title', '{"title":"Colazione"}')
                    """,
                arguments: [UUID(), movementID])
        }

        let store = try LocalStore(writer: queue)

        guard case .setTitle(_, let id, let title) = try store.pendingMutations().first else {
            Issue.record("the edit should still be in the outbox")
            return
        }
        #expect(id == movementID)
        #expect(title == "Colazione")
    }
}
