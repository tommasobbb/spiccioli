import Foundation
import GRDB
import SpiccioliCore

/// The user's data on this device, readable and editable offline.
///
/// The tables hold what the server last sent. Edits wait in the outbox and are laid over the
/// tables when reading, so the app shows them at once; when the server refuses one (conflict,
/// rejected) it is dropped and the server's value shows again, with nothing to undo.
public final class LocalStore: Sendable {
    let writer: any DatabaseWriter

    init(writer: any DatabaseWriter) throws {
        self.writer = writer
        try Schema.migrator.migrate(writer)
    }

    /// The store in a file, e.g. in Application Support.
    public convenience init(path: String) throws {
        try self.init(writer: try DatabasePool(path: path))
    }

    /// An empty store in memory, for tests and previews.
    public static func inMemory() throws -> LocalStore {
        try LocalStore(writer: try DatabaseQueue())
    }

    // MARK: Reading: the server's data with this device's pending edits on top

    public func movementBlocks() throws -> [MovementBlock] {
        try writer.read(Self.visibleBlocks)
    }

    /// The movements now, then again after every change (a pull, an edit). For SwiftUI.
    public func movementBlockUpdates() -> some AsyncSequence<[MovementBlock], any Error> {
        ValueObservation.tracking(Self.visibleBlocks).values(in: writer)
    }

    public func accounts() throws -> [Account] {
        try writer.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM accounts ORDER BY name").map(
                Account.init(row:))
        }
    }

    /// Every category, archived ones included, with this device's pending edits on top.
    public func categories() throws -> [SpiccioliCore.Category] {
        try writer.read(Self.visibleCategories)
    }

    /// The categories now, then again after every change. For SwiftUI.
    public func categoryUpdates() -> some AsyncSequence<[SpiccioliCore.Category], any Error> {
        ValueObservation.tracking(Self.visibleCategories).values(in: writer)
    }

    /// The rules in the order they are tried, with this device's pending edits on top.
    public func rules() throws -> [Rule] {
        try writer.read(Self.visibleRules)
    }

    /// The rules now, then again after every change. For SwiftUI.
    public func ruleUpdates() -> some AsyncSequence<[Rule], any Error> {
        ValueObservation.tracking(Self.visibleRules).values(in: writer)
    }

    /// Edits not on the server yet.
    public func pendingEditCount() throws -> Int {
        try writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM outbox") ?? 0 }
    }

    static func visibleBlocks(_ db: Database) throws -> [MovementBlock] {
        var blocks = try MovementBlock.fetchAll(db)
        let index = Dictionary(uniqueKeysWithValues: blocks.enumerated().map { ($1.id, $0) })
        for mutation in try Outbox.all(db) {
            guard let movementID = mutation.movementID, let position = index[movementID] else {
                continue
            }
            blocks[position] = blocks[position].applying(mutation)
        }
        return blocks
    }

    static func visibleCategories(_ db: Database) throws -> [Category] {
        var categories = try Category.fetchAll(db)
        for case .upsertCategory(_, let category) in try Outbox.all(db) {
            if let position = categories.firstIndex(where: { $0.id == category.id }) {
                categories[position] = category
            } else {
                categories.append(category)
            }
        }
        return categories
    }

    static func visibleRules(_ db: Database) throws -> [Rule] {
        var rules = try Rule.fetchAll(db)
        for mutation in try Outbox.all(db) {
            switch mutation {
            case .upsertRule(_, let rule):
                rules.removeAll { $0.id == rule.id }
                rules.append(rule)
            case .deleteRule(_, let ruleID):
                rules.removeAll { $0.id == ruleID }
            default:
                continue
            }
        }
        return rules.sorted { ($0.position, $0.id.uuidString) < ($1.position, $1.id.uuidString) }
    }

    // MARK: Editing: works offline, reaches the server at the next sync

    public func setTitle(_ title: String?, movementID: UUID) throws {
        try enqueue(.setTitle(id: UUID.v7(), movementID: movementID, title: title))
    }

    public func setReview(_ review: Review, movementID: UUID) throws {
        try enqueue(.setReview(id: UUID.v7(), movementID: movementID, review: review))
    }

    /// The whole block: splits left out are removed. They must add up to the amount (rule 1)
    /// and each category must exist and fit its split's kind.
    public func replaceSplits(_ splits: [Split], movementID: UUID) throws {
        try writer.write { db in
            guard let block = try MovementBlock.fetchOne(db, id: movementID),
                let base = try Outbox.splitsBase(movementID: movementID, db)
            else { throw StoreError.movementNotFound }
            do throws(SplitsError) {
                try block.movement.checkSplits(splits)
            } catch {
                throw StoreError.invalidSplits(error)
            }
            let tree = CategoryTree(try Self.visibleCategories(db))
            for split in splits {
                let category = try split.categoryID.map { id in
                    guard let category = tree[id] else { throw StoreError.categoryNotFound }
                    return category
                }
                do throws(ClassificationError) {
                    try split.checkCategory(category)
                } catch {
                    throw StoreError.invalidClassification(error)
                }
            }
            try Outbox.enqueue(
                .replaceSplits(
                    id: UUID.v7(), movementID: movementID, baseSplitsVersion: base, splits: splits),
                db)
        }
    }

    /// A new category, placed after its siblings. Returns it as it will be sent.
    @discardableResult
    public func createCategory(name: String, kind: CategoryKind, parentID: UUID?) throws
        -> SpiccioliCore.Category
    {
        try writer.write { db in
            let current = try Self.visibleCategories(db)
            let category = Category(
                id: UUID.v7(), parentID: parentID, kind: kind, key: nil,
                name: Category.cleanName(name),
                position: CategoryTree(current).nextPosition(under: parentID, kind: kind),
                archivedAt: nil)
            try Self.enqueueCategory(category, among: current, db)
            return category
        }
    }

    /// The new value of a category (rename, move, reorder, archive or restore).
    public func updateCategory(_ category: SpiccioliCore.Category) throws {
        try writer.write { db in
            let current = try Self.visibleCategories(db)
            guard current.contains(where: { $0.id == category.id }) else {
                throw StoreError.categoryNotFound
            }
            var category = category
            category.name = Category.cleanName(category.name)
            try Self.enqueueCategory(category, among: current, db)
        }
    }

    private static func enqueueCategory(
        _ category: Category, among current: [Category], _ db: Database
    ) throws {
        do throws(CategoryError) {
            try category.check(among: current)
        } catch {
            throw StoreError.invalidCategory(error)
        }
        try Outbox.enqueue(.upsertCategory(id: UUID.v7(), category: category), db)
    }

    /// A new rule or the new value of one. Checked like the server does, plus the category
    /// fitting the kind.
    public func saveRule(_ rule: Rule) throws {
        try writer.write { db in
            var rule = rule
            rule.text = Rule.cleanText(rule.text)
            let category = try rule.categoryID.map { id in
                guard let category = CategoryTree(try Self.visibleCategories(db))[id] else {
                    throw StoreError.categoryNotFound
                }
                return category
            }
            do throws(RuleError) {
                try rule.check(category: category)
            } catch {
                throw StoreError.invalidRule(error)
            }
            try Outbox.enqueue(.upsertRule(id: UUID.v7(), rule: rule), db)
        }
    }

    public func deleteRule(id: UUID) throws {
        try writer.write { db in
            guard try Self.visibleRules(db).contains(where: { $0.id == id }) else {
                throw StoreError.ruleNotFound
            }
            try Outbox.enqueue(.deleteRule(id: UUID.v7(), ruleID: id), db)
        }
    }

    /// Where a new rule goes: after the others, so it does not take over older ones.
    public func nextRulePosition() throws -> Int {
        try (rules().map(\.position).max() ?? -1) + 1
    }

    /// Runs the rules over the movements as this device sees them and queues what changes.
    /// Safe to call any time: when everything already follows the rules it queues nothing.
    /// Returns how many edits it queued.
    @discardableResult
    public func applyRules() throws -> Int {
        try writer.write { db in
            let engine = RuleEngine(
                rules: try Self.visibleRules(db), categories: try Self.visibleCategories(db))
            guard !engine.rules.isEmpty else { return 0 }
            let mutations = engine.mutations(
                for: try Self.visibleBlocks(db), newID: { UUID.v7() })
            for mutation in mutations { try Outbox.enqueue(mutation, db) }
            return mutations.count
        }
    }

    private func enqueue(_ mutation: Mutation) throws {
        try writer.write { db in
            guard let movementID = mutation.movementID,
                try MovementBlock.fetchOne(db, id: movementID) != nil
            else { throw StoreError.movementNotFound }
            try Outbox.enqueue(mutation, db)
        }
    }

    // MARK: Sync (used by SyncEngine)

    /// Ask the server for the changes after this version.
    func lastVersion() throws -> Int64 {
        try writer.read { db in
            try Int64.fetchOne(db, sql: "SELECT last_version FROM sync_state") ?? 0
        }
    }

    /// Stores one page from the server, all or nothing.
    func apply(_ page: ChangePage) throws {
        try writer.write { db in
            for row in page.connections {
                try row.deletedAt == nil
                    ? row.value.save(db) : delete("connections", row.value.id, db)
            }
            for row in page.accounts {
                try row.deletedAt == nil ? row.value.save(db) : delete("accounts", row.value.id, db)
            }
            for row in page.balances {
                try row.deletedAt == nil
                    ? row.value.save(db) : delete("balance_snapshots", row.value.id, db)
            }
            for row in page.categories {
                try row.deletedAt == nil
                    ? row.value.save(db) : delete("categories", row.value.id, db)
            }
            for row in page.rules {
                try row.deletedAt == nil ? row.value.save(db) : delete("rules", row.value.id, db)
            }
            for row in page.movements {  // a deleted movement takes its splits with it
                try row.deletedAt == nil
                    ? row.value.save(db) : delete("movements", row.value.id, db)
            }
            try db.execute(
                sql: "UPDATE sync_state SET last_version = MAX(last_version, ?)",
                arguments: [page.until])
        }
    }

    func pendingMutations() throws -> [Mutation] {
        try writer.read(Outbox.all)
    }

    /// What the server answered to `pushed`. Applied edits become the server's data; edits the
    /// server refused are dropped. Either way they leave the outbox.
    func acknowledge(pushed: [Mutation], results: [MutationResult]) throws {
        let byID = Dictionary(uniqueKeysWithValues: pushed.map { ($0.id, $0) })
        try writer.write { db in
            for result in results {
                guard let mutation = byID[result.id] else { continue }
                try Outbox.remove(id: mutation.id, db)
                guard result.outcome == .applied else { continue }
                switch mutation {
                case .upsertCategory(_, let category):
                    try category.save(db)  // the next pull brings the server's archive time
                    continue
                case .upsertRule(_, let rule):
                    try rule.save(db)
                    continue
                case .deleteRule(_, let ruleID):
                    try delete("rules", ruleID, db)
                    continue
                default:
                    break
                }
                guard let movementID = mutation.movementID,
                    var block = try MovementBlock.fetchOne(db, id: movementID)
                else { continue }
                block = block.applying(mutation)
                if let version = result.splitsVersion {
                    block.splitsVersion = version
                    try Outbox.rebaseSplits(movementID: movementID, onto: version, db)
                }
                try block.save(db)
            }
        }
    }

    private func delete(_ table: String, _ id: UUID, _ db: Database) throws {
        try db.execute(sql: "DELETE FROM \(table) WHERE id = ?", arguments: [id])
    }
}

extension UUID {
    /// Time-ordered UUID v7, like the server's: ids are created by whoever creates the object.
    static func v7(now: Date = Date()) -> UUID {
        var bytes = (0..<16).map { _ in UInt8.random(in: .min ... .max) }
        let millis = UInt64(now.timeIntervalSince1970 * 1000)
        for i in 0..<6 { bytes[i] = UInt8((millis >> (8 * (5 - i))) & 0xFF) }
        bytes[6] = (bytes[6] & 0x0F) | 0x70  // version 7
        bytes[8] = (bytes[8] & 0x3F) | 0x80  // RFC 4122 variant
        return UUID(
            uuid: (
                bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
            ))
    }
}
