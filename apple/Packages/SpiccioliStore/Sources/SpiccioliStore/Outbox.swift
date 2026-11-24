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

    /// The base for a new split block: the pending block's, or the server's. Nil: the server
    /// does not know the movement (yet).
    static func splitsBase(movementID: UUID, _ db: Database) throws -> Int64? {
        for pending in try pendingBlocks(movementID: movementID, db) {
            switch pending {
            case .replaceSplits(_, _, let base, _), .upsertManualMovement(_, _, let base),
                .upsertGeneratedMovement(_, _, let base):
                return base
            default:
                continue
            }
        }
        return try Int64.fetchOne(
            db, sql: "SELECT splits_version FROM movements WHERE id = ?", arguments: [movementID])
    }

    /// Every pending edit of one movement: e.g. a typed movement deleted before it was sent.
    static func removeAll(movementID: UUID, _ db: Database) throws {
        try db.execute(
            sql: "DELETE FROM outbox WHERE target_kind = ? AND target_id = ?",
            arguments: [TargetKind.movement, movementID])
    }

    /// Whether a typed (or generated) movement is still only on this device.
    static func isNewTypedMovement(_ movementID: UUID, _ db: Database) throws -> Bool {
        let inTable =
            try Bool.fetchOne(
                db, sql: "SELECT 1 FROM movements WHERE id = ?", arguments: [movementID]) ?? false
        return !inTable
    }

    static func remove(id: UUID, _ db: Database) throws {
        try db.execute(sql: "DELETE FROM outbox WHERE id = ?", arguments: [id])
    }

    /// The server took a split block from this device: a pending block for the same movement
    /// now builds on the new version.
    static func rebaseSplits(movementID: UUID, onto version: Int64, _ db: Database) throws {
        for pending in try pendingBlocks(movementID: movementID, db) {
            let rebased: Mutation
            switch pending {
            case .replaceSplits(let id, _, _, let splits):
                rebased = .replaceSplits(
                    id: id, movementID: movementID, baseSplitsVersion: version, splits: splits)
            case .upsertManualMovement(let id, let block, _):
                rebased = .upsertManualMovement(id: id, block: block, baseSplitsVersion: version)
            case .upsertGeneratedMovement(let id, let block, _):
                rebased = .upsertGeneratedMovement(
                    id: id, block: block, baseSplitsVersion: version)
            default:
                continue
            }
            try db.execute(
                sql: "UPDATE outbox SET payload = ? WHERE id = ?",
                arguments: [try payload(of: rebased), rebased.id])
        }
    }

    /// Pending edits that carry a split block for this movement.
    private static func pendingBlocks(movementID: UUID, _ db: Database) throws -> [Mutation] {
        try Row.fetchAll(
            db,
            sql: """
                SELECT * FROM outbox
                WHERE target_kind = ? AND target_id = ? AND kind IN (?, ?, ?)
                ORDER BY seq DESC
                """,
            arguments: [
                TargetKind.movement, movementID, Kind.replaceSplits.rawValue,
                Kind.upsertManualMovement.rawValue, Kind.upsertGeneratedMovement.rawValue,
            ]
        ).map(mutation(from:))
    }

    // --- row ↔ Mutation ---------------------------------------------------------------------

    private enum Kind: String {
        case setTitle = "set_title"
        case setReview = "set_review"
        case replaceSplits = "replace_splits"
        case upsertCategory = "upsert_category"
        case upsertPerson = "upsert_person"
        case upsertEvent = "upsert_event"
        case upsertRule = "upsert_rule"
        case deleteRule = "delete_rule"
        case upsertAccount = "upsert_account"
        case upsertManualMovement = "upsert_manual_movement"
        case upsertGeneratedMovement = "upsert_generated_movement"
        case deleteMovement = "delete_movement"
        case addBalanceSnapshot = "add_balance_snapshot"
        case mergeMovements = "merge_movements"
        case unmergeMovements = "unmerge_movements"
        case dismissSuggestion = "dismiss_suggestion"
        case linkTransfer = "link_transfer"
        case unlinkTransfer = "unlink_transfer"

        init(_ mutation: Mutation) {
            switch mutation {
            case .setTitle: self = .setTitle
            case .setReview: self = .setReview
            case .replaceSplits: self = .replaceSplits
            case .upsertCategory: self = .upsertCategory
            case .upsertPerson: self = .upsertPerson
            case .upsertEvent: self = .upsertEvent
            case .upsertRule: self = .upsertRule
            case .deleteRule: self = .deleteRule
            case .upsertAccount: self = .upsertAccount
            case .upsertManualMovement: self = .upsertManualMovement
            case .upsertGeneratedMovement: self = .upsertGeneratedMovement
            case .deleteMovement: self = .deleteMovement
            case .addBalanceSnapshot: self = .addBalanceSnapshot
            case .mergeMovements: self = .mergeMovements
            case .unmergeMovements: self = .unmergeMovements
            case .dismissSuggestion: self = .dismissSuggestion
            case .linkTransfer: self = .linkTransfer
            case .unlinkTransfer: self = .unlinkTransfer
            }
        }
    }

    /// `outbox.target_kind`.
    private enum TargetKind {
        static let movement = "movement"
        static let category = "category"
        static let person = "person"
        static let event = "event"
        static let rule = "rule"
        static let account = "account"
        static let balance = "balance"
        static let suggestion = "suggestion"
    }

    private static func target(of mutation: Mutation) -> (kind: String, id: UUID) {
        switch mutation.target {
        case .movement(let id): (TargetKind.movement, id)
        case .category(let id): (TargetKind.category, id)
        case .person(let id): (TargetKind.person, id)
        case .event(let id): (TargetKind.event, id)
        case .rule(let id): (TargetKind.rule, id)
        case .account(let id): (TargetKind.account, id)
        case .balance(let id): (TargetKind.balance, id)
        case .suggestion(let id): (TargetKind.suggestion, id)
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
        /// A person's name (the id is the target).
        var name: String?
        var event: EventPayload?
        var rule: RulePayload?
        var account: AccountPayload?
        var movement: MovementPayload?
        var snapshot: SnapshotPayload?
        var survivorID: UUID?
        var suggestion: SuggestionPayload?
        /// A link or an unlink: the other half (the first one is the target).
        var linkedWith: UUID?
        /// An unmerge: the two movements as they will be, whole (the survivor is the target).
        var survivor: BlockPayload?
        var merged: BlockPayload?
    }

    /// A whole movement with its splits, any origin: for an unmerge, where the bank's facts
    /// come back too.
    private struct BlockPayload: Codable {
        var id: UUID
        var accountID: UUID
        var sourceRecordID: UUID?
        var date: String
        var bookingDate: String?
        var amount: String
        var currency: String
        var originalAmount: String?
        var originalCurrency: String?
        var baseAmount: String
        var baseCurrency: String
        var counterparty: String?
        var description: String
        var title: String?
        var status: String
        var origin: String
        var review: String
        var transferWith: UUID?
        var createdAt: Date
        var splits: [SplitPayload]
        var splitsVersion: Int64
    }

    private struct SuggestionPayload: Codable {
        var kind: String
        var a: UUID
        var b: UUID
    }

    private struct AccountPayload: Codable {
        var key: String?
        var name: String?
        var type: String
        var feed: String
        var currency: String
        var connectionID: UUID?
        var archivedAt: Date?
        var isTracked: Bool?  // missing in rows written before it existed: tracked
    }

    /// A typed or generated movement's facts. Splits travel in `Payload.splits`.
    private struct MovementPayload: Codable {
        var accountID: UUID
        var date: String
        var amount: String
        var currency: String
        var counterparty: String?
        var description: String
        var title: String?
        var review: String
        var createdAt: Date
        /// A generated half: the movement whose transfer it mirrors.
        var transferWith: UUID?
    }

    private struct SnapshotPayload: Codable {
        var accountID: UUID
        var amount: String
        var currency: String
        var observedAt: Date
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
        var transferAccountID: UUID?
        var sure: Bool
    }

    private struct SplitPayload: Codable {
        var id: UUID
        var amount: String
        var currency: String
        var kind: String?
        var classifiedBy: String
        var categoryID: UUID?
        var transferAccountID: UUID?
        // Optional: rows queued before advances decode without them.
        var advance: AdvancePayload?
        var allocations: [AllocationPayload]?
        // Optional: rows queued before people decode without them.
        var personID: UUID?
        // Optional: rows queued before events decode without them.
        var eventID: UUID?
    }

    private struct AdvancePayload: Codable {
        var mode: String
        var parts: Int?
        var myPart: String?
        var currency: String?
        var closedOn: String?
        var debtors: [DebtorPayload]?
    }

    private struct DebtorPayload: Codable {
        var personID: UUID
        var share: String?
        var currency: String?
    }

    private struct AllocationPayload: Codable {
        var expenseSplitID: UUID
        var amount: String
        var currency: String
    }

    private struct EventPayload: Codable {
        var name: String
        var startDate: String?
        var endDate: String?
        var archivedAt: Date?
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
            payload.splits = splits.map(splitPayload)
        case .upsertCategory(_, let category):
            payload.category = CategoryPayload(
                parentID: category.parentID, kind: category.kind.rawValue, key: category.key,
                name: category.name, position: category.position, archivedAt: category.archivedAt)
        case .upsertPerson(_, let person):
            payload.name = person.name
        case .upsertEvent(_, let event):
            payload.event = EventPayload(
                name: event.name, startDate: event.startDate?.iso, endDate: event.endDate?.iso,
                archivedAt: event.archivedAt)
        case .upsertRule(_, let rule):
            payload.rule = RulePayload(
                position: rule.position, text: rule.text, accountID: rule.accountID,
                direction: rule.direction.rawValue, amountMin: rule.amountMin.map(text),
                amountMax: rule.amountMax.map(text), kind: rule.kind.rawValue,
                categoryID: rule.categoryID, transferAccountID: rule.transferAccountID,
                sure: rule.sure)
        case .deleteRule, .deleteMovement:
            break
        case .upsertAccount(_, let account):
            payload.account = AccountPayload(
                key: account.key, name: account.name, type: account.type.rawValue,
                feed: account.feed.rawValue, currency: account.currency,
                connectionID: account.connectionID, archivedAt: account.archivedAt,
                isTracked: account.isTracked)
        case .upsertManualMovement(_, let block, let base),
            .upsertGeneratedMovement(_, let block, let base):
            let m = block.movement
            payload.baseSplitsVersion = base
            payload.splits = block.splits.map(splitPayload)
            payload.movement = MovementPayload(
                accountID: m.accountID, date: m.date.iso, amount: text(m.amount.amount),
                currency: m.amount.currency, counterparty: m.counterparty,
                description: m.description, title: m.title, review: m.review.rawValue,
                createdAt: m.createdAt, transferWith: m.transferWith)
        case .addBalanceSnapshot(_, let snapshot):
            payload.snapshot = SnapshotPayload(
                accountID: snapshot.accountID, amount: text(snapshot.amount.amount),
                currency: snapshot.amount.currency, observedAt: snapshot.observedAt)
        case .mergeMovements(_, let survivorID, _):
            payload.survivorID = survivorID
        case .unmergeMovements(_, let survivor, let merged, let base):
            payload.baseSplitsVersion = base
            payload.survivor = blockPayload(survivor)
            payload.merged = blockPayload(merged)
        case .dismissSuggestion(_, let dismissed):
            payload.suggestion = SuggestionPayload(
                kind: dismissed.kind.rawValue, a: dismissed.a, b: dismissed.b)
        case .linkTransfer(_, _, let b), .unlinkTransfer(_, _, let b):
            payload.linkedWith = b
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
        case .upsertPerson:
            guard let name = payload.name else { throw StoreError.corrupt(column: "payload") }
            return .upsertPerson(id: id, person: Person(id: targetID, name: name))
        case .upsertEvent:
            guard let event = payload.event else { throw StoreError.corrupt(column: "payload") }
            let days = try [event.startDate, event.endDate].map { iso in
                try iso.map { iso in
                    guard let day = try? CalendarDay(iso: iso) else {
                        throw StoreError.corrupt(column: "payload")
                    }
                    return day
                }
            }
            return .upsertEvent(
                id: id,
                event: Event(
                    id: targetID, name: event.name, startDate: days[0], endDate: days[1],
                    archivedAt: event.archivedAt))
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
                    amountMax: bounds[1], kind: kind, categoryID: rule.categoryID,
                    transferAccountID: rule.transferAccountID, sure: rule.sure))
        case .deleteRule:
            return .deleteRule(id: id, ruleID: targetID)
        case .upsertAccount:
            guard let account = payload.account, let type = AccountType(rawValue: account.type),
                let feed = Feed(rawValue: account.feed)
            else { throw StoreError.corrupt(column: "payload") }
            return .upsertAccount(
                id: id,
                account: Account(
                    id: targetID, connectionID: account.connectionID, key: account.key,
                    name: account.name, type: type, feed: feed, currency: account.currency,
                    archivedAt: account.archivedAt, isTracked: account.isTracked ?? true))
        case .upsertManualMovement, .upsertGeneratedMovement:
            let generated = kind == .upsertGeneratedMovement
            guard let m = payload.movement, let base = payload.baseSplitsVersion,
                let splits = payload.splits, let date = try? CalendarDay(iso: m.date),
                let amount = try? Money(parsing: m.amount, currency: m.currency),
                let review = Review(rawValue: m.review),
                !generated || m.transferWith != nil
            else { throw StoreError.corrupt(column: "payload") }
            let movement = Movement(
                id: targetID, accountID: m.accountID, sourceRecordID: nil, date: date,
                bookingDate: date, amount: amount, originalAmount: nil, baseAmount: amount,
                counterparty: m.counterparty, description: m.description, title: m.title,
                status: .booked, origin: generated ? .generated : .manual, review: review,
                mergedInto: nil, transferWith: generated ? m.transferWith : nil,
                createdAt: m.createdAt)
            let block = MovementBlock(
                movement: movement, splits: try splits.map(split(from:)), splitsVersion: base)
            return generated
                ? .upsertGeneratedMovement(id: id, block: block, baseSplitsVersion: base)
                : .upsertManualMovement(id: id, block: block, baseSplitsVersion: base)
        case .deleteMovement:
            return .deleteMovement(id: id, movementID: targetID)
        case .addBalanceSnapshot:
            guard let snapshot = payload.snapshot,
                let amount = try? Money(parsing: snapshot.amount, currency: snapshot.currency)
            else { throw StoreError.corrupt(column: "payload") }
            return .addBalanceSnapshot(
                id: id,
                snapshot: BalanceSnapshot(
                    id: targetID, accountID: snapshot.accountID, amount: amount, type: .booked,
                    observedAt: snapshot.observedAt))
        case .mergeMovements:
            guard let survivorID = payload.survivorID else {
                throw StoreError.corrupt(column: "payload")
            }
            return .mergeMovements(id: id, survivorID: survivorID, mergedID: targetID)
        case .unmergeMovements:
            guard let base = payload.baseSplitsVersion, let survivor = payload.survivor,
                let merged = payload.merged, survivor.id == targetID
            else { throw StoreError.corrupt(column: "payload") }
            return .unmergeMovements(
                id: id, survivor: try block(from: survivor), merged: try block(from: merged),
                baseSplitsVersion: base)
        case .dismissSuggestion:
            guard let suggestion = payload.suggestion,
                let suggestionKind = SuggestionKind(rawValue: suggestion.kind)
            else { throw StoreError.corrupt(column: "payload") }
            return .dismissSuggestion(
                id: id,
                dismissed: DismissedSuggestion(
                    id: targetID, kind: suggestionKind, a: suggestion.a, b: suggestion.b))
        case .linkTransfer:
            guard let b = payload.linkedWith else { throw StoreError.corrupt(column: "payload") }
            return .linkTransfer(id: id, a: targetID, b: b)
        case .unlinkTransfer:
            guard let b = payload.linkedWith else { throw StoreError.corrupt(column: "payload") }
            return .unlinkTransfer(id: id, a: targetID, b: b)
        }
    }

    private static func blockPayload(_ block: MovementBlock) -> BlockPayload {
        let m = block.movement
        return BlockPayload(
            id: m.id, accountID: m.accountID, sourceRecordID: m.sourceRecordID, date: m.date.iso,
            bookingDate: m.bookingDate?.iso, amount: text(m.amount.amount),
            currency: m.amount.currency, originalAmount: m.originalAmount.map { text($0.amount) },
            originalCurrency: m.originalAmount?.currency, baseAmount: text(m.baseAmount.amount),
            baseCurrency: m.baseAmount.currency, counterparty: m.counterparty,
            description: m.description, title: m.title, status: m.status.rawValue,
            origin: m.origin.rawValue, review: m.review.rawValue, transferWith: m.transferWith,
            createdAt: m.createdAt, splits: block.splits.map(splitPayload),
            splitsVersion: block.splitsVersion)
    }

    private static func block(from p: BlockPayload) throws -> MovementBlock {
        guard let date = try? CalendarDay(iso: p.date),
            let amount = try? Money(parsing: p.amount, currency: p.currency),
            let base = try? Money(parsing: p.baseAmount, currency: p.baseCurrency),
            let status = MovementStatus(rawValue: p.status),
            let origin = Origin(rawValue: p.origin), let review = Review(rawValue: p.review)
        else { throw StoreError.corrupt(column: "payload") }
        var bookingDate: CalendarDay?
        if let day = p.bookingDate {
            guard let parsed = try? CalendarDay(iso: day) else {
                throw StoreError.corrupt(column: "payload")
            }
            bookingDate = parsed
        }
        var original: Money?
        if let value = p.originalAmount, let currency = p.originalCurrency {
            guard let parsed = try? Money(parsing: value, currency: currency) else {
                throw StoreError.corrupt(column: "payload")
            }
            original = parsed
        }
        let movement = Movement(
            id: p.id, accountID: p.accountID, sourceRecordID: p.sourceRecordID, date: date,
            bookingDate: bookingDate, amount: amount, originalAmount: original, baseAmount: base,
            counterparty: p.counterparty, description: p.description, title: p.title,
            status: status, origin: origin, review: review, mergedInto: nil,
            transferWith: p.transferWith, createdAt: p.createdAt)
        return MovementBlock(
            movement: movement, splits: try p.splits.map(split(from:)),
            splitsVersion: p.splitsVersion)
    }

    private static func splitPayload(_ split: Split) -> SplitPayload {
        SplitPayload(
            id: split.id, amount: text(split.amount.amount), currency: split.amount.currency,
            kind: split.kind?.rawValue, classifiedBy: split.classifiedBy.rawValue,
            categoryID: split.categoryID, transferAccountID: split.transferAccountID,
            advance: split.advance.map(advancePayload),
            allocations: split.allocations.map {
                AllocationPayload(
                    expenseSplitID: $0.expenseSplitID, amount: text($0.amount.amount),
                    currency: $0.amount.currency)
            },
            personID: split.personID, eventID: split.eventID)
    }

    private static func advancePayload(_ advance: Advance) -> AdvancePayload {
        let closedOn = advance.closedOn?.iso
        let debtors = advance.debtors.map {
            DebtorPayload(
                personID: $0.personID, share: $0.share.map { text($0.amount) },
                currency: $0.share?.currency)
        }
        switch advance.mode {
        case .equalSplit(let parts):
            return AdvancePayload(
                mode: "equal_split", parts: parts, closedOn: closedOn, debtors: debtors)
        case .myPart(let part):
            return AdvancePayload(
                mode: "my_part", myPart: text(part.amount), currency: part.currency,
                closedOn: closedOn, debtors: debtors)
        case .unknown:
            return AdvancePayload(mode: "unknown", closedOn: closedOn, debtors: debtors)
        }
    }

    private static func advance(from payload: AdvancePayload) throws -> Advance {
        let corrupt = StoreError.corrupt(column: "payload")
        let closedOn = try payload.closedOn.map { iso in
            guard let day = try? CalendarDay(iso: iso) else { throw corrupt }
            return day
        }
        let debtors = try (payload.debtors ?? []).map { debtor in
            guard let share = debtor.share else { return Debtor(personID: debtor.personID) }
            guard let currency = debtor.currency,
                let money = try? Money(parsing: share, currency: currency)
            else { throw corrupt }
            return Debtor(personID: debtor.personID, share: money)
        }
        switch payload.mode {
        case "equal_split":
            guard let parts = payload.parts else { throw corrupt }
            return Advance(mode: .equalSplit(parts: parts), closedOn: closedOn, debtors: debtors)
        case "my_part":
            guard let amount = payload.myPart, let currency = payload.currency,
                let part = try? Money(parsing: amount, currency: currency)
            else { throw corrupt }
            return Advance(mode: .myPart(part), closedOn: closedOn, debtors: debtors)
        case "unknown":
            return Advance(mode: .unknown, closedOn: closedOn, debtors: debtors)
        default:
            throw corrupt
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
        let allocations = try (payload.allocations ?? []).map { allocation in
            guard
                let amount = try? Money(parsing: allocation.amount, currency: allocation.currency)
            else { throw StoreError.corrupt(column: "payload") }
            return RefundAllocation(expenseSplitID: allocation.expenseSplitID, amount: amount)
        }
        return Split(
            id: payload.id, amount: amount, kind: kind, classifiedBy: classifiedBy,
            categoryID: payload.categoryID, transferAccountID: payload.transferAccountID,
            advance: try payload.advance.map(advance(from:)), allocations: allocations,
            personID: payload.personID, eventID: payload.eventID)
    }
}
