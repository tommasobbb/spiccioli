import Foundation
import GRDB
import SpiccioliCore

// Edits waiting for the server, oldest first. A newer edit of the same kind on the same target
// (a movement, a category, a rule) replaces the older one (each mutation sets a value: only the last
// one matters). A new split block keeps the base of the one it replaces: it was built on top of
// that edit, not on a newer server block.
enum Outbox {
    static func all(_ db: Database) throws -> [Mutation] {
        try Row.fetchAll(db, sql: "SELECT * FROM outbox ORDER BY seq").map(mutation(from:))
    }

    static func enqueue(_ mutation: Mutation, _ db: Database) throws {
        let kind = Kind(mutation)
        let (targetKind, targetID) = target(of: mutation)
        try db.execute(
            sql: "DELETE FROM outbox WHERE target_kind = ? AND target_id = ? AND kind = ?",
            arguments: [targetKind, targetID, kind.rawValue])
        try db.execute(
            sql: """
                INSERT INTO outbox (id, target_kind, target_id, kind, payload)
                VALUES (?, ?, ?, ?, ?)
                """,
            arguments: [
                mutation.id, targetKind, targetID, kind.rawValue, try payload(of: mutation),
            ]
        )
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
            db,
            sql: "SELECT * FROM outbox WHERE target_kind = ? AND target_id = ? AND kind = ?",
            arguments: [TargetKind.movement, movementID, Kind.replaceSplits.rawValue]
        ).map(mutation(from:))
    }

    // --- row ↔ Mutation ---------------------------------------------------------------------

    private enum Kind: String {
        case setTitle = "set_title"
        case setReview = "set_review"
        case replaceSplits = "replace_splits"
        case upsertCategory = "upsert_category"
        case upsertRule = "upsert_rule"
        case deleteRule = "delete_rule"

        init(_ mutation: Mutation) {
            switch mutation {
            case .setTitle: self = .setTitle
            case .setReview: self = .setReview
            case .replaceSplits: self = .replaceSplits
            case .upsertCategory: self = .upsertCategory
            case .upsertRule: self = .upsertRule
            case .deleteRule: self = .deleteRule
            }
        }
    }

    /// `outbox.target_kind`.
    private enum TargetKind {
        static let movement = "movement"
        static let category = "category"
        static let rule = "rule"
    }

    private static func target(of mutation: Mutation) -> (kind: String, id: UUID) {
        switch mutation.target {
        case .movement(let id): (TargetKind.movement, id)
        case .category(let id): (TargetKind.category, id)
        case .rule(let id): (TargetKind.rule, id)
        }
    }

    /// The JSON in `outbox.payload`. Amounts are strings, like everywhere else.
    /// New fields are optional, so payloads written by an older version still decode.
    private struct Payload: Codable {
        var title: String?
        var review: String?
        var baseSplitsVersion: Int64?
        var splits: [SplitPayload]?
        var category: CategoryPayload?
        var rule: RulePayload?
    }

    private struct RulePayload: Codable {
        var position: Int
        var text: String?
        var accountID: UUID?
        var direction: String
        var amountMin: String?
        var amountMax: String?
        var kind: String
        var categoryID: UUID?
        var sure: Bool
    }

    private struct SplitPayload: Codable {
        var id: UUID
        var amount: String
        var currency: String
        var kind: String?
        var classifiedBy: String
        var categoryID: UUID?
    }

    private struct CategoryPayload: Codable {
        var parentID: UUID?
        var kind: String
        var key: String?
        var name: String?
        var position: Int
        var archivedAt: Date?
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
                    kind: $0.kind?.rawValue, classifiedBy: $0.classifiedBy.rawValue,
                    categoryID: $0.categoryID)
            }
        case .upsertCategory(_, let category):
            payload.category = CategoryPayload(
                parentID: category.parentID, kind: category.kind.rawValue, key: category.key,
                name: category.name, position: category.position, archivedAt: category.archivedAt)
        case .upsertRule(_, let rule):
            payload.rule = RulePayload(
                position: rule.position, text: rule.text, accountID: rule.accountID,
                direction: rule.direction.rawValue, amountMin: rule.amountMin.map(text),
                amountMax: rule.amountMax.map(text), kind: rule.kind.rawValue,
                categoryID: rule.categoryID, sure: rule.sure)
        case .deleteRule:
            break
        }
        return String(decoding: try JSONEncoder().encode(payload), as: UTF8.self)
    }

    private static func mutation(from row: Row) throws -> Mutation {
        let id: UUID = try row.value("id")
        let targetID: UUID = try row.value("target_id")
        let json: String = try row.value("payload")
        guard let kind = Kind(rawValue: try row.value("kind")),
            let payload = try? JSONDecoder().decode(Payload.self, from: Data(json.utf8))
        else { throw StoreError.corrupt(column: "payload") }
        switch kind {
        case .setTitle:
            return .setTitle(id: id, movementID: targetID, title: payload.title)
        case .setReview:
            guard let review = payload.review.flatMap(Review.init(rawValue:)) else {
                throw StoreError.corrupt(column: "payload")
            }
            return .setReview(id: id, movementID: targetID, review: review)
        case .replaceSplits:
            guard let base = payload.baseSplitsVersion, let splits = payload.splits else {
                throw StoreError.corrupt(column: "payload")
            }
            return .replaceSplits(
                id: id, movementID: targetID, baseSplitsVersion: base,
                splits: try splits.map(split(from:)))
        case .upsertCategory:
            guard let category = payload.category,
                let categoryKind = CategoryKind(rawValue: category.kind)
            else { throw StoreError.corrupt(column: "payload") }
            return .upsertCategory(
                id: id,
                category: Category(
                    id: targetID, parentID: category.parentID, kind: categoryKind,
                    key: category.key, name: category.name, position: category.position,
                    archivedAt: category.archivedAt))
        case .upsertRule:
            guard let rule = payload.rule,
                let direction = RuleDirection(rawValue: rule.direction),
                let kind = SplitKind(rawValue: rule.kind)
            else { throw StoreError.corrupt(column: "payload") }
            let bounds = [rule.amountMin, rule.amountMax].map { $0.flatMap(decimal) }
            guard bounds[0] != nil || rule.amountMin == nil,
                bounds[1] != nil || rule.amountMax == nil
            else { throw StoreError.corrupt(column: "payload") }
            return .upsertRule(
                id: id,
                rule: Rule(
                    id: targetID, position: rule.position, text: rule.text,
                    accountID: rule.accountID, direction: direction, amountMin: bounds[0],
                    amountMax: bounds[1], kind: kind, categoryID: rule.categoryID, sure: rule.sure))
        case .deleteRule:
            return .deleteRule(id: id, ruleID: targetID)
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
        return Split(
            id: payload.id, amount: amount, kind: kind, classifiedBy: classifiedBy,
            categoryID: payload.categoryID)
    }
}
