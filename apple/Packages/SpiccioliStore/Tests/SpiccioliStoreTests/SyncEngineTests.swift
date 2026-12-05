import Foundation
import SpiccioliCore
import Testing

@testable import SpiccioliStore

// MARK: - A server in memory

/// Behaves like `GET`/`POST /v1/changes`: one version per write, pages cut between versions,
/// edits are "set this value", a split block built on an old version is a conflict, and the
/// same block sent twice is applied once.
actor FakeServer: ChangesRemote {
    private var version: Int64 = 1
    private var accounts = [cash()]  // version 1
    private var balances: [Synced<BalanceSnapshot>] = []
    private var blocks: [UUID: Synced<MovementBlock>] = [:]
    private var categories: [UUID: Synced<Category>] = [:]
    private var rules: [UUID: Synced<Rule>] = [:]
    private var dismissals: [UUID: Synced<DismissedSuggestion>] = [:]
    private(set) var pushes: [[Mutation]] = []
    private(set) var pulls = 0
    private var offline = false
    private var loseNextResponse = false
    private var beforePull: (@Sendable () async throws -> Void)?

    func goOffline() { offline = true }

    func seed(_ account: Account) {
        version += 1
        accounts.append(Synced(account, version: version, deletedAt: nil))
    }
    func goOnline() { offline = false }
    /// The next push is applied, then the answer never reaches the device.
    func loseTheNextResponse() { loseNextResponse = true }
    /// Runs when a pull arrives, before answering: e.g. the user edits meanwhile.
    func onPull(_ hook: @escaping @Sendable () async throws -> Void) { beforePull = hook }

    @discardableResult
    func seed(_ block: MovementBlock) -> MovementBlock {
        version += 1
        var block = block
        block.splitsVersion = version
        blocks[block.id] = Synced(block, version: version, deletedAt: nil)
        return block
    }

    @discardableResult
    func seed(_ category: Category) -> Category {
        version += 1
        categories[category.id] = Synced(category, version: version, deletedAt: nil)
        return category
    }

    func block(_ id: UUID) -> MovementBlock? { blocks[id]?.value }
    func category(_ id: UUID) -> Category? { categories[id]?.value }
    func rule(_ id: UUID) -> Synced<Rule>? { rules[id] }
    func synced(_ id: UUID) -> Synced<MovementBlock>? { blocks[id] }
    func balanceCount() -> Int { balances.count }
    func dismissalCount() -> Int { dismissals.count }

    /// The bank's row arrives: a movement from a source, not classified yet.
    @discardableResult
    func arriveFromBank(_ block: MovementBlock) -> MovementBlock { seed(block) }

    func add(_ account: Account) {
        version += 1
        accounts.append(Synced(account, version: version, deletedAt: nil))
    }

    /// Another device changes the movement.
    func editElsewhere(_ id: UUID, _ edit: @Sendable (inout MovementBlock) -> Void) {
        guard var block = blocks[id]?.value else { return }
        let before = block.splits
        edit(&block)
        version += 1
        if block.splits != before { block.splitsVersion = version }
        blocks[id] = Synced(block, version: version, deletedAt: nil)
    }

    func changes(since: Int64, limit: Int) async throws -> ChangePage {
        pulls += 1
        if let beforePull { try await beforePull() }
        if offline { throw URLError(.notConnectedToInternet) }
        let versions = Set(
            accounts.map(\.version) + blocks.values.map(\.version)
                + categories.values.map(\.version) + rules.values.map(\.version)
                + balances.map(\.version) + dismissals.values.map(\.version)
        )
        .filter { $0 > since }.sorted()
        var taken: [Int64] = []
        var rows = 0
        for version in versions {
            let count =
                accounts.count { $0.version == version }
                + blocks.values.count { $0.version == version }
                + categories.values.count { $0.version == version }
                + rules.values.count { $0.version == version }
                + balances.count { $0.version == version }
                + dismissals.values.count { $0.version == version }
            if !taken.isEmpty && rows + count > limit { break }
            taken.append(version)
            rows += count
        }
        let included = Set(taken)
        return ChangePage(
            until: taken.last ?? since, hasMore: taken.count < versions.count,
            accounts: accounts.filter { included.contains($0.version) },
            balances: balances.filter { included.contains($0.version) },
            categories: categories.values.filter { included.contains($0.version) },
            rules: rules.values.filter { included.contains($0.version) },
            dismissedSuggestions: dismissals.values.filter { included.contains($0.version) },
            movements: blocks.values.filter { included.contains($0.version) }
                .sorted { $0.version < $1.version })
    }

    func push(_ mutations: [Mutation]) async throws -> [MutationResult] {
        if offline { throw URLError(.notConnectedToInternet) }
        pushes.append(mutations)
        let stamp = version + 1  // one version per batch, like one transaction on the server
        var results: [MutationResult] = []
        for mutation in mutations { results.append(apply(mutation, stamp: stamp)) }
        if results.contains(where: { $0.outcome == .applied }) { version = stamp }
        if loseNextResponse {
            loseNextResponse = false
            throw URLError(.networkConnectionLost)
        }
        return results
    }

    private func apply(_ mutation: Mutation, stamp: Int64) -> MutationResult {
        if case .upsertCategory(_, var category) = mutation {
            do {
                try category.check(among: categories.values.map(\.value))
            } catch {
                return MutationResult(
                    id: mutation.id, outcome: .rejected, rejection: error.rawValue)
            }
            category.archivedAt = category.isArchived ? Date(timeIntervalSince1970: 0) : nil
            categories[category.id] = Synced(category, version: stamp, deletedAt: nil)
            return MutationResult(id: mutation.id, outcome: .applied)
        }
        switch mutation {
        case .upsertRule(_, let rule):
            rules[rule.id] = Synced(rule, version: stamp, deletedAt: nil)
            return MutationResult(id: mutation.id, outcome: .applied)
        case .deleteRule(_, let ruleID):
            if let rule = rules[ruleID] {
                rules[ruleID] = Synced(rule.value, version: stamp, deletedAt: Date())
            }
            return MutationResult(id: mutation.id, outcome: .applied)
        case .upsertAccount(_, let account):
            accounts.removeAll { $0.value.id == account.id }
            accounts.append(Synced(account, version: stamp, deletedAt: nil))
            return MutationResult(id: mutation.id, outcome: .applied)
        case .renameAccount(_, let accountID, let name):
            guard let i = accounts.firstIndex(where: { $0.value.id == accountID }) else {
                return MutationResult(id: mutation.id, outcome: .rejected, rejection: "not_found")
            }
            var account = accounts[i].value
            account.name = name
            accounts[i] = Synced(account, version: stamp, deletedAt: nil)
            return MutationResult(id: mutation.id, outcome: .applied)
        case .addBalanceSnapshot(_, let snapshot):
            balances.append(Synced(snapshot, version: stamp, deletedAt: nil))
            return MutationResult(id: mutation.id, outcome: .applied)
        case .upsertManualMovement(_, var typed, let base):
            if let current = blocks[typed.id]?.value {
                guard current.movement.sourceRecordID == nil else {
                    return MutationResult(
                        id: mutation.id, outcome: .rejected, rejection: "not_manual")
                }
                guard base == current.splitsVersion else {
                    return MutationResult(id: mutation.id, outcome: .conflict)
                }
            }
            typed.splitsVersion = stamp
            blocks[typed.id] = Synced(typed, version: stamp, deletedAt: nil)
            return MutationResult(id: mutation.id, outcome: .applied, splitsVersion: stamp)
        case .upsertGeneratedMovement(_, var half, let base):
            if let current = blocks[half.id]?.value, base != current.splitsVersion {
                return MutationResult(id: mutation.id, outcome: .conflict)
            }
            half.splitsVersion = stamp
            blocks[half.id] = Synced(half, version: stamp, deletedAt: nil)
            if let sourceID = half.movement.transferWith, var source = blocks[sourceID]?.value {
                source.movement.transferWith = half.id  // the two halves point to each other
                blocks[sourceID] = Synced(source, version: stamp, deletedAt: nil)
            }
            return MutationResult(id: mutation.id, outcome: .applied, splitsVersion: stamp)
        case .deleteMovement(_, let movementID):
            guard let block = blocks[movementID]?.value else {
                return MutationResult(id: mutation.id, outcome: .rejected, rejection: "not_found")
            }
            blocks[movementID] = Synced(block, version: stamp, deletedAt: Date())
            return MutationResult(id: mutation.id, outcome: .applied)
        case .dismissSuggestion(_, let no):
            dismissals[no.id] = dismissals[no.id] ?? Synced(no, version: stamp, deletedAt: nil)
            return MutationResult(id: mutation.id, outcome: .applied)
        case .linkTransfer(_, let a, let b):
            guard let first = blocks[a]?.value, let second = blocks[b]?.value else {
                return MutationResult(id: mutation.id, outcome: .rejected, rejection: "not_found")
            }
            for half in [first, second] {
                blocks[half.id] = Synced(half.applying(mutation), version: stamp, deletedAt: nil)
            }
            return MutationResult(id: mutation.id, outcome: .applied)
        case .unlinkTransfer(_, let a, let b):
            guard let first = blocks[a]?.value, let second = blocks[b]?.value else {
                return MutationResult(id: mutation.id, outcome: .rejected, rejection: "not_found")
            }
            for half in [first, second] {
                blocks[half.id] = Synced(half.applying(mutation), version: stamp, deletedAt: nil)
            }
            return MutationResult(id: mutation.id, outcome: .applied)
        case .mergeMovements(_, let survivorID, let mergedID):
            guard let survivor = blocks[survivorID]?.value, var merged = blocks[mergedID]?.value
            else {
                return MutationResult(id: mutation.id, outcome: .rejected, rejection: "not_found")
            }
            blocks[survivorID] = Synced(
                Reconciliation.merged(survivor: survivor, other: merged), version: stamp,
                deletedAt: nil)
            merged.movement.mergedInto = survivorID
            blocks[mergedID] = Synced(merged, version: stamp, deletedAt: Date())
            return MutationResult(id: mutation.id, outcome: .applied)
        case .unmergeMovements(_, var survivor, var merged, let base):
            guard blocks[merged.id]?.value.movement.mergedInto == survivor.id else {
                return MutationResult(id: mutation.id, outcome: .rejected, rejection: "not_merged")
            }
            guard base == blocks[survivor.id]?.value.splitsVersion else {
                return MutationResult(id: mutation.id, outcome: .conflict)
            }
            (survivor.splitsVersion, merged.splitsVersion) = (stamp, stamp)
            blocks[survivor.id] = Synced(survivor, version: stamp, deletedAt: nil)
            blocks[merged.id] = Synced(merged, version: stamp, deletedAt: nil)
            return MutationResult(id: mutation.id, outcome: .applied, splitsVersion: stamp)
        default:
            break
        }
        guard let movementID = mutation.movementID, var block = blocks[movementID]?.value else {
            return MutationResult(id: mutation.id, outcome: .rejected, rejection: "not_found")
        }
        var splitsVersion: Int64?
        if case .replaceSplits(_, _, let base, let splits) = mutation {
            if splits.contains(where: { $0.categoryID.map { categories[$0] == nil } ?? false }) {
                return MutationResult(
                    id: mutation.id, outcome: .rejected, rejection: "category_not_found")
            }
            if splits == block.splits {  // the same block sent again
                return MutationResult(
                    id: mutation.id, outcome: .applied, splitsVersion: block.splitsVersion)
            }
            guard base == block.splitsVersion else {
                return MutationResult(id: mutation.id, outcome: .conflict)
            }
            splitsVersion = stamp
        }
        block = block.applying(mutation)
        if let splitsVersion { block.splitsVersion = splitsVersion }
        blocks[block.id] = Synced(block, version: stamp, deletedAt: nil)
        return MutationResult(id: mutation.id, outcome: .applied, splitsVersion: splitsVersion)
    }
}

/// Always says "there is more" without moving on.
private struct StuckServer: ChangesRemote {
    func changes(since: Int64, limit: Int) async throws -> ChangePage {
        ChangePage(until: since, hasMore: true)
    }
    func push(_ mutations: [Mutation]) async throws -> [MutationResult] { [] }
}

/// A device: its own store, talking to the shared server.
private func device(_ server: FakeServer, pageSize: Int = 500) throws -> (LocalStore, SyncEngine) {
    let store = try LocalStore.inMemory()
    return (store, SyncEngine(store: store, remote: server, pageSize: pageSize))
}

// MARK: - Tests

@Suite("SyncEngine")
struct SyncEngineTests {
    @Test func anOfflineEditReachesTheServerAtTheNextSync() async throws {
        let server = FakeServer()
        let block = await server.seed(coffee())
        let (store, engine) = try device(server)
        try await engine.sync()
        await server.goOffline()

        try store.setTitle("Colazione", movementID: block.id)
        await #expect(throws: URLError.self) { try await engine.sync() }
        await server.goOnline()
        let report = try await engine.sync()

        #expect(report == SyncReport(applied: 1))
        #expect(await server.block(block.id)?.movement.title == "Colazione")
        #expect(try store.pendingEditCount() == 0)
        #expect(try stored(store, block.id)?.movement.title == "Colazione")
    }

    @Test func anEditOnOneDeviceArrivesOnTheOther() async throws {
        let server = FakeServer()
        let block = await server.seed(coffee())
        let (phone, phoneEngine) = try device(server)
        let (mac, macEngine) = try device(server)
        try await phoneEngine.sync()
        try await macEngine.sync()

        try phone.setTitle("Colazione", movementID: block.id)
        try phone.setReview(.seen, movementID: block.id)
        try await phoneEngine.sync()
        try await macEngine.sync()

        let onMac = try #require(try mac.movementBlocks().first)
        #expect(onMac.movement.title == "Colazione")
        #expect(onMac.movement.review == .seen)
    }

    @Test func splitsChangedOnAnotherDeviceWinAndOurEditIsDropped() async throws {
        let server = FakeServer()
        let block = await server.seed(coffee())
        let (store, engine) = try device(server)
        try await engine.sync()
        let macSplits = [split("-1.00"), split("-0.20", kind: .refund)]
        await server.editElsewhere(block.id) { $0.splits = macSplits }

        try store.replaceSplits([split("-0.60"), split("-0.60")], movementID: block.id)
        let report = try await engine.sync()

        #expect(report == SyncReport(conflicts: 1))
        #expect(try store.movementBlocks().first?.splits == macSplits)
        #expect(try store.pendingEditCount() == 0)
    }

    @Test func anEditThatCanNeverApplyIsRejectedNotAConflict() async throws {
        let server = FakeServer()
        let (store, engine) = try device(server)
        let gone = Account(
            id: UUID(), connectionID: nil, name: "Buoni", type: .cash, feed: .manual,
            currency: "EUR")
        // Here, but gone on the server.
        try store.apply(
            ChangePage(
                until: 1, hasMore: false, accounts: [Synced(gone, version: 1, deletedAt: nil)]))

        try store.renameAccount(gone.id, to: "Portafoglio")
        let report = try await engine.sync()

        #expect(report == SyncReport(rejected: 1))
        #expect(try store.pendingEditCount() == 0)
    }

    @Test func aLostAnswerIsSafeToSendAgain() async throws {
        let server = FakeServer()
        let block = await server.seed(coffee())
        let (store, engine) = try device(server)
        try await engine.sync()
        try store.setTitle("Colazione", movementID: block.id)
        try store.replaceSplits([split("-1.00"), split("-0.20")], movementID: block.id)
        await server.loseTheNextResponse()

        await #expect(throws: URLError.self) { try await engine.sync() }
        #expect(try store.pendingEditCount() == 2)  // the device cannot know it arrived
        let report = try await engine.sync()

        let pushes = await server.pushes
        #expect(pushes.count == 2)
        #expect(pushes[0].map(\.id) == pushes[1].map(\.id))  // the same edits, sent again
        #expect(report == SyncReport(applied: 2))
        let onServer = try #require(await server.block(block.id))
        #expect(onServer.movement.title == "Colazione")
        #expect(onServer.splits.map(\.amount) == [eur("-1.00"), eur("-0.20")])
        #expect(try store.movementBlocks() == [onServer])
    }

    @Test func anEditMadeDuringThePullIsNotCoveredByIt() async throws {
        let server = FakeServer()
        let block = await server.seed(coffee())
        let (store, engine) = try device(server)
        try await engine.sync()
        await server.editElsewhere(block.id) { $0.movement.title = "From the Mac" }
        await server.onPull { try store.setTitle("Colazione", movementID: block.id) }

        try await engine.sync()

        #expect(try stored(store, block.id)?.movement.title == "From the Mac")
        #expect(try store.movementBlocks().first?.movement.title == "Colazione")
        #expect(try store.pendingEditCount() == 1)
    }

    @Test func offlineNothingIsLost() async throws {
        let server = FakeServer()
        let block = await server.seed(coffee())
        let (store, engine) = try device(server)
        try await engine.sync()
        let version = try store.lastVersion()
        try store.setTitle("Colazione", movementID: block.id)
        await server.goOffline()

        await #expect(throws: URLError.self) { try await engine.sync() }

        #expect(try store.pendingEditCount() == 1)
        #expect(try store.lastVersion() == version)
        #expect(try store.movementBlocks().first?.movement.title == "Colazione")
    }

    @Test func everyPageArrives() async throws {
        let server = FakeServer()
        for _ in 0..<3 { await server.seed(coffee()) }  // with the account: versions 1...4
        let (store, engine) = try device(server, pageSize: 2)

        try await engine.sync()

        #expect(await server.pulls == 2)
        #expect(try store.movementBlocks().count == 3)
        #expect(try store.accounts().count == 1)
        #expect(try store.lastVersion() == 4)
    }

    @Test func aServerThatDoesNotMoveOnStopsTheSync() async throws {
        let engine = SyncEngine(store: try LocalStore.inMemory(), remote: StuckServer())

        await #expect(throws: SyncError.serverDidNotAdvance(since: 0)) { try await engine.sync() }
    }

    @Test func twoSyncsAtOnceRunOnce() async throws {
        let server = FakeServer()
        let block = await server.seed(coffee())
        let (store, engine) = try device(server)
        try await engine.sync()
        try store.setTitle("Colazione", movementID: block.id)
        await server.onPull { try await Task.sleep(for: .milliseconds(50)) }

        async let first = engine.sync()
        async let second = engine.sync()
        let reports = try await [first, second]

        #expect(reports == [SyncReport(applied: 1), SyncReport(applied: 1)])
        #expect(await server.pushes.count == 1)
        #expect(await server.pulls == 2)  // the first sync, and one for both of these
    }
}

@Suite("SyncEngine with categories")
struct CategorySyncTests {
    @Test func aCategoryCreatedOfflineClassifiesAMovementOnTheOtherDevice() async throws {
        let server = FakeServer()
        let block = await server.seed(coffee())
        let eatingOut = await server.seed(category(nil, key: "eating_out"))
        let (phone, phoneEngine) = try device(server)
        let (mac, macEngine) = try device(server)
        try await phoneEngine.sync()
        try await macEngine.sync()
        await server.goOffline()

        let pizza = try phone.createCategory(name: "Pizza", kind: .expense, parentID: eatingOut.id)
        let splits = try #require(try phone.movementBlocks().first)
            .classified(as: .expense, category: pizza)
        try phone.replaceSplits(splits, movementID: block.id)
        await server.goOnline()
        let report = try await phoneEngine.sync()
        try await macEngine.sync()

        #expect(report == SyncReport(applied: 2))
        #expect(try mac.categories().first { $0.id == pizza.id }?.name == "Pizza")
        #expect(try mac.movementBlocks().first?.splits.first?.categoryID == pizza.id)
        #expect(try phone.pendingEditCount() == 0)
    }

    @Test func aRenameOnOneDeviceArrivesOnTheOther() async throws {
        let server = FakeServer()
        let groceries = await server.seed(category(nil, key: "groceries"))
        let (phone, phoneEngine) = try device(server)
        let (mac, macEngine) = try device(server)
        try await phoneEngine.sync()
        try await macEngine.sync()

        var renamed = groceries
        renamed.name = "Supermercato"
        try phone.updateCategory(renamed)
        try await phoneEngine.sync()
        try await macEngine.sync()

        #expect(try mac.categories().map(\.name) == ["Supermercato"])
        #expect(try mac.categories().map(\.key) == ["groceries"])
    }
    @Test func cashLeftUntrackedOnOneDeviceIsUntrackedOnTheOther() async throws {
        let server = FakeServer()
        let (phone, phoneEngine) = try device(server)
        let (mac, macEngine) = try device(server)
        try await phoneEngine.sync()
        try await macEngine.sync()

        var cash = try #require(try phone.accounts().first { $0.type == .cash })
        cash.isTracked = false
        try phone.saveAccount(cash)
        #expect(try phone.accounts().first { $0.id == cash.id }?.isTracked == false)
        try await phoneEngine.sync()
        try await macEngine.sync()

        #expect(try mac.accounts().first { $0.id == cash.id }?.isTracked == false)
        #expect(try phone.pendingEditCount() == 0)
    }

    @Test func aBankAccountRenamedOnOneDeviceIsRenamedOnTheOther() async throws {
        let server = FakeServer()
        await server.seed(bank())
        let (phone, phoneEngine) = try device(server)
        let (mac, macEngine) = try device(server)
        try await phoneEngine.sync()
        try await macEngine.sync()

        try phone.renameAccount(bankID, to: "Revolut CHF")
        try await phoneEngine.sync()
        try await macEngine.sync()

        #expect(try mac.accounts().first { $0.id == bankID }?.name == "Revolut CHF")
        #expect(try phone.accounts().first { $0.id == bankID }?.name == "Revolut CHF")
        #expect(try phone.pendingEditCount() == 0)
    }
}
