import Foundation
import SpiccioliCore
import Testing

@testable import SpiccioliStore

// MARK: - Fixtures

func rule(
    _ text: String? = "bar", position: Int = 0, kind: SplitKind = .expense,
    category: UUID? = nil, sure: Bool = false, min: String? = nil, id: UUID = UUID()
) -> Rule {
    Rule(
        id: id, position: position, text: text, amountMin: min.map { Decimal(string: $0)! },
        kind: kind, categoryID: category, sure: sure)
}

/// A coffee nobody classified yet: one split, `.auto`, as the server creates it.
func newCoffee(id: UUID = UUID()) -> MovementBlock {
    coffee(
        id: id, splits: [Split(id: UUID(), amount: eur("-1.20"), kind: nil, classifiedBy: .auto)])
}

// MARK: - Tests

@Suite("Rules in the store")
struct RuleStoreTests {
    @Test func aSavedRuleShowsAtOnceAndWaitsForTheServer() throws {
        let store = try LocalStore.inMemory()
        let bar = rule("  Bar Mario ", min: "1.5")

        try store.saveRule(bar)

        let saved = try #require(try store.rules().first)
        #expect(saved.text == "Bar Mario")
        #expect(saved.amountMin == Decimal(string: "1.5"))
        #expect(try store.pendingEditCount() == 1)
    }

    @Test func reorderedRulesAreSavedTogether() throws {
        let store = try LocalStore.inMemory()
        let bar = rule("bar", position: 0)
        let tram = rule("tram", position: 1)
        try store.saveRules([bar, tram])
        var first = tram
        first.position = 0
        var second = bar
        second.position = 1

        try store.saveRules([first, second])

        #expect(try store.rules().map(\.id) == [tram.id, bar.id])
        // The newer value of each rule replaces the older one in the outbox.
        #expect(try store.pendingEditCount() == 2)
    }

    @Test func aBatchWithABadRuleSavesNothing() throws {
        let store = try LocalStore.inMemory()

        #expect(throws: StoreError.invalidRule(.noCondition)) {
            try store.saveRules([rule("bar"), rule(" ")])
        }
        #expect(try store.pendingEditCount() == 0)
    }

    @Test func aRuleWithoutConditionsIsRefused() throws {
        let store = try LocalStore.inMemory()

        #expect(throws: StoreError.invalidRule(.noCondition)) { try store.saveRule(rule(" ")) }
    }

    @Test func aRuleWhoseCategoryDoesNotFitIsRefused() throws {
        let store = try LocalStore.inMemory()
        let salary = category(nil, kind: .income, key: "salary")
        try store.apply(categoryPage(1, [salary]))

        #expect(throws: StoreError.invalidRule(.categoryDoesNotFitKind)) {
            try store.saveRule(rule(category: salary.id))
        }
        #expect(throws: StoreError.categoryNotFound) { try store.saveRule(rule(category: UUID())) }
    }

    @Test func rulesComeInPriorityOrder() throws {
        let store = try LocalStore.inMemory()
        try store.saveRule(rule("b", position: 1))
        try store.saveRule(rule("a", position: 0))

        #expect(try store.rules().map(\.text) == ["a", "b"])
        #expect(try store.nextRulePosition() == 2)
    }

    @Test func aDeletedRuleDisappearsAtOnce() throws {
        let store = try LocalStore.inMemory()
        let bar = rule()
        try store.apply(
            ChangePage(until: 1, hasMore: false, rules: [Synced(bar, version: 1, deletedAt: nil)]))

        _ = try store.deleteRule(id: bar.id)

        #expect(try store.rules().isEmpty)
        #expect(throws: StoreError.ruleNotFound) { try store.deleteRule(id: bar.id) }
    }

    @Test func rulesFromTheServerAreStoredAndDeletedOnesRemoved() throws {
        let store = try LocalStore.inMemory()
        let bar = rule()
        try store.apply(
            ChangePage(until: 1, hasMore: false, rules: [Synced(bar, version: 1, deletedAt: nil)]))
        #expect(try store.rules() == [bar])

        try store.apply(
            ChangePage(
                until: 2, hasMore: false, rules: [Synced(bar, version: 2, deletedAt: Date())]))

        #expect(try store.rules().isEmpty)
    }

    @Test func applyingRulesClassifiesAndQueuesOnlyWhatChanges() throws {
        let store = try LocalStore.inMemory()
        let block = newCoffee()
        try store.apply(page(1, [block]))
        try store.saveRule(rule(sure: true))

        #expect(try store.applyRules() == 2)  // the split, and "seen"
        #expect(try store.applyRules() == 0)  // already done

        let shown = try #require(try store.movementBlocks().first)
        #expect(shown.splits.first?.kind == .expense)
        #expect(shown.splits.first?.classifiedBy == .auto)
        #expect(shown.movement.review == .seen)
    }

    @Test func applyingRulesLeavesMyClassificationAlone() throws {
        let store = try LocalStore.inMemory()
        let block = newCoffee()
        try store.apply(page(1, [block]))
        try store.replaceSplits(
            [
                Split(
                    id: block.splits[0].id, amount: eur("-1.20"), kind: .income, classifiedBy: .user
                )
            ],
            movementID: block.id)
        try store.saveRule(rule())

        #expect(try store.applyRules() == 0)
        #expect(try store.movementBlocks().first?.splits.first?.kind == .income)
    }

    @Test func withoutRulesNothingHappens() throws {
        let store = try LocalStore.inMemory()
        try store.apply(page(1, [newCoffee()]))

        #expect(try store.applyRules() == 0)
    }
}

@Suite("Rules and the sync")
struct RuleSyncTests {
    @Test func aRuleMadeOnOneDeviceClassifiesOnBoth() async throws {
        let server = FakeServer()
        let block = await server.seed(newCoffee())
        let phone = try LocalStore.inMemory()
        let mac = try LocalStore.inMemory()
        let phoneEngine = SyncEngine(store: phone, remote: server)
        let macEngine = SyncEngine(store: mac, remote: server)
        try await phoneEngine.sync()
        try await macEngine.sync()

        try phone.saveRule(rule(sure: true))
        let report = try await phoneEngine.sync()
        try await macEngine.sync()

        #expect(report.applied == 3)  // the rule, then the split and the review it caused
        #expect(await server.block(block.id)?.splits.first?.kind == .expense)
        let onMac = try #require(try mac.movementBlocks().first)
        #expect(onMac.splits.first?.kind == .expense)
        #expect(onMac.movement.review == .seen)
        #expect(try mac.rules().count == 1)
        #expect(try mac.pendingEditCount() == 0)  // the Mac agrees: nothing left to change
    }

    @Test func aNewMovementIsClassifiedRightAfterItArrives() async throws {
        let server = FakeServer()
        let phone = try LocalStore.inMemory()
        let engine = SyncEngine(store: phone, remote: server)
        try phone.saveRule(rule())
        try await engine.sync()

        let block = await server.seed(newCoffee())
        try await engine.sync()

        #expect(await server.block(block.id)?.splits.first?.kind == .expense)
        #expect(try phone.pendingEditCount() == 0)
    }

    @Test func aDeletedRuleIsDeletedOnTheServer() async throws {
        let server = FakeServer()
        let phone = try LocalStore.inMemory()
        let engine = SyncEngine(store: phone, remote: server)
        let bar = rule()
        try phone.saveRule(bar)
        try await engine.sync()

        phone.release(try phone.deleteRule(id: bar.id))
        try await engine.sync()

        #expect(await server.rule(bar.id)?.deletedAt != nil)
        #expect(try phone.rules().isEmpty)
    }
}
