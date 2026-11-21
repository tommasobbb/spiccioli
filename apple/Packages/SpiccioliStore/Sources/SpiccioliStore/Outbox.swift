import Foundation
import GRDB
import SpiccioliCore

// Edits waiting for the server, oldest first. A newer edit of the same kind on the same movement
// replaces the older one (each mutation sets a value: only the last one matters). A new split
// block keeps the base of the one it replaces: it was built on top of that edit, not on a newer
// server block.
enum Outbox {
    static func all(_ db: Database) throws -> [Mutation] {
        try Row.fetchAll(db, sql: "SELECT * FROM outbox ORDER BY seq").map(mutation(from:))
    }

    static func enqueue(_ mutation: Mutation, _ db: Database) throws {
        let kind = Kind(mutation)
        try db.execute(
            sql: "DELETE FROM outbox WHERE movement_id = ? AND kind = ?",
            arguments: [mutation.movementID, kind.rawValue])
        try db.execute(
            sql: "INSERT INTO outbox (id, movement_id, kind, payload) VALUES (?, ?, ?, ?)",
            arguments: [mutation.id, mutation.movementID, kind.rawValue, try payload(of: mutation)])
    }

    /// The base for a new split block: the pending block's, or the server's.
    static func splitsBase(movementID: UUID, _ db: Database) throws -> Int64? {
        if let pending = try pendingSplits(movementID: movementID, db),
            case .replaceSplits(_, _, let base, _) = pending
        {
            return base
        }
        return try Int64.fetchOne(
            db, sql: "SELECT splits_version FROM movements WHERE id = ?", arguments: [movementID])
    }

    static func remove(id: UUID, _ db: Database) throws {
        try db.execute(sql: "DELETE FROM outbox WHERE id = ?", arguments: [id])
    }

    /// The server took a split block from this device: a pending block for the same movement
    /// now builds on the new version.
    static func rebaseSplits(movementID: UUID, onto version: Int64, _ db: Database) throws {
        guard let pending = try pendingSplits(movementID: movementID, db),
            case .replaceSplits(let id, _, _, let splits) = pending
        else { return }
        let rebased = Mutation.replaceSplits(
            id: id, movementID: movementID, baseSplitsVersion: version, splits: splits)
        try db.execute(
            sql: "UPDATE outbox SET payload = ? WHERE id = ?",
            arguments: [try payload(of: rebased), id])
    }

    private static func pendingSplits(movementID: UUID, _ db: Database) throws -> Mutation? {
        try Row.fetchOne(
            db, sql: "SELECT * FROM outbox WHERE movement_id = ? AND kind = ?",
            arguments: [movementID, Kind.replaceSplits.rawValue]
        ).map(mutation(from:))
    }

    // --- row ↔ Mutation ---------------------------------------------------------------------

    private enum Kind: String {
        case setTitle = "set_title"
        case setReview = "set_review"
        case replaceSplits = "replace_splits"

        init(_ mutation: Mutation) {
            switch mutation {
            case .setTitle: self = .setTitle
            case .setReview: self = .setReview
            case .replaceSplits: self = .replaceSplits
            }
        }
    }

    /// The JSON in `outbox.payload`. Amounts are strings, like everywhere else.
    private struct Payload: Codable {
        var title: String?
        var review: String?
        var baseSplitsVersion: Int64?
        var splits: [SplitPayload]?
    }

    private struct SplitPayload: Codable {
        var id: UUID
        var amount: String
        var currency: String
        var kind: String?
        var classifiedBy: String
    }

    private static func payload(of mutation: Mutation) throws -> String {
        var payload = Payload()
        switch mutation {
        case .setTitle(_, _, let title):
            payload.title = title
        case .setReview(_, _, let review):
            payload.review = review.rawValue
        case .replaceSplits(_, _, let base, let splits):
            payload.baseSplitsVersion = base
            payload.splits = splits.map {
                SplitPayload(
                    id: $0.id, amount: text($0.amount.amount), currency: $0.amount.currency,
                    kind: $0.kind?.rawValue, classifiedBy: $0.classifiedBy.rawValue)
            }
        }
        return String(decoding: try JSONEncoder().encode(payload), as: UTF8.self)
    }

    private static func mutation(from row: Row) throws -> Mutation {
        let id: UUID = try row.value("id")
        let movementID: UUID = try row.value("movement_id")
        let json: String = try row.value("payload")
        guard let kind = Kind(rawValue: try row.value("kind")),
            let payload = try? JSONDecoder().decode(Payload.self, from: Data(json.utf8))
        else { throw StoreError.corrupt(column: "payload") }
        switch kind {
        case .setTitle:
            return .setTitle(id: id, movementID: movementID, title: payload.title)
        case .setReview:
            guard let review = payload.review.flatMap(Review.init(rawValue:)) else {
                throw StoreError.corrupt(column: "payload")
            }
            return .setReview(id: id, movementID: movementID, review: review)
        case .replaceSplits:
            guard let base = payload.baseSplitsVersion, let splits = payload.splits else {
                throw StoreError.corrupt(column: "payload")
            }
            return .replaceSplits(
                id: id, movementID: movementID, baseSplitsVersion: base,
                splits: try splits.map(split(from:)))
        }
    }

    private static func split(from payload: SplitPayload) throws -> Split {
        guard let amount = try? Money(parsing: payload.amount, currency: payload.currency),
            let classifiedBy = ClassifiedBy(rawValue: payload.classifiedBy)
        else { throw StoreError.corrupt(column: "payload") }
        let kind = try payload.kind.map { raw in
            guard let kind = SplitKind(rawValue: raw) else {
                throw StoreError.corrupt(column: "payload")
            }
            return kind
        }
        return Split(id: payload.id, amount: amount, kind: kind, classifiedBy: classifiedBy)
    }
}
