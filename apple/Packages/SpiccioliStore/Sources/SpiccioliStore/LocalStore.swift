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

    /// Edits not on the server yet.
    public func pendingEditCount() throws -> Int {
        try writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM outbox") ?? 0 }
    }

    static func visibleBlocks(_ db: Database) throws -> [MovementBlock] {
        var blocks = try MovementBlock.fetchAll(db)
        let index = Dictionary(uniqueKeysWithValues: blocks.enumerated().map { ($1.id, $0) })
        for mutation in try Outbox.all(db) {
            guard let position = index[mutation.movementID] else { continue }
            blocks[position] = blocks[position].applying(mutation)
        }
        return blocks
    }

    // MARK: Editing: works offline, reaches the server at the next sync

    public func setTitle(_ title: String?, movementID: UUID) throws {
        try enqueue(.setTitle(id: UUID.v7(), movementID: movementID, title: title))
    }

    public func setReview(_ review: Review, movementID: UUID) throws {
        try enqueue(.setReview(id: UUID.v7(), movementID: movementID, review: review))
    }

    /// The whole block: splits left out are removed. They must add up to the amount (rule 1).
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
            try Outbox.enqueue(
                .replaceSplits(
                    id: UUID.v7(), movementID: movementID, baseSplitsVersion: base, splits: splits),
                db)
        }
    }

    private func enqueue(_ mutation: Mutation) throws {
        try writer.write { db in
            guard try MovementBlock.fetchOne(db, id: mutation.movementID) != nil else {
                throw StoreError.movementNotFound
            }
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
                guard result.outcome == .applied,
                    var block = try MovementBlock.fetchOne(db, id: mutation.movementID)
                else { continue }
                block = block.applying(mutation)
                if let version = result.splitsVersion {
                    block.splitsVersion = version
                    try Outbox.rebaseSplits(movementID: mutation.movementID, onto: version, db)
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
