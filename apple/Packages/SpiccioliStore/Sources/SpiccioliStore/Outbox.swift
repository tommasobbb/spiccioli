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

    /// The place of the newest edit, 0 if none waits.
    static func lastSequence(_ db: Database) throws -> Int64 {
        try Int64.fetchOne(db, sql: "SELECT MAX(seq) FROM outbox") ?? 0
    }

    /// The edits queued after `sequence`.
    static func ids(after sequence: Int64, _ db: Database) throws -> [UUID] {
        try UUID.fetchAll(
            db, sql: "SELECT id FROM outbox WHERE seq > ? ORDER BY seq", arguments: [sequence])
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
        case deleteEvent = "delete_event"
        case upsertRule = "upsert_rule"
        case deleteRule = "delete_rule"
        case upsertAccount = "upsert_account"
        case renameAccount = "rename_account"
        case upsertManualMovement = "upsert_manual_movement"
        case upsertGeneratedMovement = "upsert_generated_movement"
        case deleteMovement = "delete_movement"
        case addBalanceSnapshot = "add_balance_snapshot"
        case mergeMovements = "merge_movements"
        case unmergeMovements = "unmerge_movements"
        case dismissSuggestion = "dismiss_suggestion"
        case linkTransfer = "link_transfer"
        case unlinkTransfer = "unlink_transfer"
        case setTrackingStart = "set_tracking_start"
        case setHomeCards = "set_home_cards"

        init(_ mutation: Mutation) {
            switch mutation {
            case .setTitle: self = .setTitle
            case .setReview: self = .setReview
            case .replaceSplits: self = .replaceSplits
            case .upsertCategory: self = .upsertCategory
            case .upsertPerson: self = .upsertPerson
            case .upsertEvent: self = .upsertEvent
            case .deleteEvent: self = .deleteEvent
            case .upsertRule: self = .upsertRule
            case .deleteRule: self = .deleteRule
            case .upsertAccount: self = .upsertAccount
            case .renameAccount: self = .renameAccount
            case .upsertManualMovement: self = .upsertManualMovement
            case .upsertGeneratedMovement: self = .upsertGeneratedMovement
            case .deleteMovement: self = .deleteMovement
            case .addBalanceSnapshot: self = .addBalanceSnapshot
            case .mergeMovements: self = .mergeMovements
            case .unmergeMovements: self = .unmergeMovements
            case .dismissSuggestion: self = .dismissSuggestion
            case .linkTransfer: self = .linkTransfer
            case .unlinkTransfer: self = .unlinkTransfer
            case .setTrackingStart: self = .setTrackingStart
            case .setHomeCards: self = .setHomeCards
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
        static let preferences = "preferences"
    }

    /// My preferences are one row with no id of their own on the device: a fixed target, so a
    /// newer edit of a field replaces the one waiting.
    private static let preferencesTarget = UUID(
        uuidString: "00000000-0000-0000-0000-000000000001")!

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
        case .preferences: (TargetKind.preferences, preferencesTarget)
        }
    }

    /// The JSON in `outbox.payload`. Amounts are strings, like everywhere else.
    /// New fields are optional, so payloads written by an older version still decode.
    /// Field names and types are the stored format: renaming one needs a migration.
    private struct Payload: Codable {
        var title: String?
        var review: String?
        var baseSplitsVersion: Int64?
        var splits: [SplitPayload]?
        var category: CategoryPayload?
        /// A person's or an account's name (the id is the target).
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
        /// The first payment day shown, ISO; left out = every movement.
        var trackingStart: String?
        /// The cards of the Home; left out = the app's own choice.
        var homeCards: [String]?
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
            payload.splits = splits.map(SplitPayload.init)
        case .upsertCategory(_, let category):
            payload.category = CategoryPayload(category)
        case .upsertPerson(_, let person):
            payload.name = person.name
        case .upsertEvent(_, let event):
            payload.event = EventPayload(event)
        case .upsertRule(_, let rule):
            payload.rule = RulePayload(rule)
        case .deleteEvent, .deleteRule, .deleteMovement:
            break
        case .upsertAccount(_, let account):
            payload.account = AccountPayload(account)
        case .renameAccount(_, _, let name):
            payload.name = name
        case .upsertManualMovement(_, let block, let base),
            .upsertGeneratedMovement(_, let block, let base):
            payload.baseSplitsVersion = base
            payload.splits = block.splits.map(SplitPayload.init)
            payload.movement = MovementPayload(block.movement)
        case .addBalanceSnapshot(_, let snapshot):
            payload.snapshot = SnapshotPayload(snapshot)
        case .mergeMovements(_, let survivorID, _):
            payload.survivorID = survivorID
        case .unmergeMovements(_, let survivor, let merged, let base):
            payload.baseSplitsVersion = base
            payload.survivor = BlockPayload(survivor)
            payload.merged = BlockPayload(merged)
        case .dismissSuggestion(_, let dismissed):
            payload.suggestion = SuggestionPayload(dismissed)
        case .linkTransfer(_, _, let b), .unlinkTransfer(_, _, let b):
            payload.linkedWith = b
        case .setTrackingStart(_, let day):
            payload.trackingStart = day?.iso
        case .setHomeCards(_, let cards):
            payload.homeCards = cards
        }
        return String(decoding: try JSONEncoder().encode(payload), as: UTF8.self)
    }

    private static func mutation(from row: Row) throws -> Mutation {
        let id: UUID = try row.value("id")
        let target: UUID = try row.value("target_id")
        let json: String = try row.value("payload")
        let kind: Kind = try parse(try row.value("kind"))
        guard let p = try? JSONDecoder().decode(Payload.self, from: Data(json.utf8)) else {
            throw corrupt
        }
        switch kind {
        case .setTitle:
            return .setTitle(id: id, movementID: target, title: p.title)
        case .setReview:
            return .setReview(id: id, movementID: target, review: try parse(required(p.review)))
        case .replaceSplits:
            return .replaceSplits(
                id: id, movementID: target, baseSplitsVersion: try required(p.baseSplitsVersion),
                splits: try required(p.splits).map { try $0.split() })
        case .upsertCategory:
            return .upsertCategory(id: id, category: try required(p.category).category(id: target))
        case .upsertPerson:
            return .upsertPerson(id: id, person: Person(id: target, name: try required(p.name)))
        case .upsertEvent:
            return .upsertEvent(id: id, event: try required(p.event).event(id: target))
        case .upsertRule:
            return .upsertRule(id: id, rule: try required(p.rule).rule(id: target))
        case .deleteEvent:
            return .deleteEvent(id: id, eventID: target)
        case .deleteRule:
            return .deleteRule(id: id, ruleID: target)
        case .upsertAccount:
            return .upsertAccount(id: id, account: try required(p.account).account(id: target))
        case .renameAccount:
            return .renameAccount(id: id, accountID: target, name: p.name)
        case .upsertManualMovement, .upsertGeneratedMovement:
            let generated = kind == .upsertGeneratedMovement
            let base = try required(p.baseSplitsVersion)
            let block = MovementBlock(
                movement: try required(p.movement).movement(id: target, generated: generated),
                splits: try required(p.splits).map { try $0.split() }, splitsVersion: base)
            return generated
                ? .upsertGeneratedMovement(id: id, block: block, baseSplitsVersion: base)
                : .upsertManualMovement(id: id, block: block, baseSplitsVersion: base)
        case .deleteMovement:
            return .deleteMovement(id: id, movementID: target)
        case .addBalanceSnapshot:
            return .addBalanceSnapshot(
                id: id, snapshot: try required(p.snapshot).snapshot(id: target))
        case .mergeMovements:
            return .mergeMovements(id: id, survivorID: try required(p.survivorID), mergedID: target)
        case .unmergeMovements:
            let survivor = try required(p.survivor)
            guard survivor.id == target else { throw corrupt }
            return .unmergeMovements(
                id: id, survivor: try survivor.block(), merged: try required(p.merged).block(),
                baseSplitsVersion: try required(p.baseSplitsVersion))
        case .dismissSuggestion:
            return .dismissSuggestion(
                id: id, dismissed: try required(p.suggestion).dismissed(id: target))
        case .linkTransfer:
            return .linkTransfer(id: id, a: target, b: try required(p.linkedWith))
        case .unlinkTransfer:
            return .unlinkTransfer(id: id, a: target, b: try required(p.linkedWith))
        case .setTrackingStart:
            return .setTrackingStart(id: id, day: try p.trackingStart.map(day(_:)))
        case .setHomeCards:
            return .setHomeCards(id: id, cards: p.homeCards)
        }
    }

    // Each payload below is built from its model and turns back into it; the id is the
    // outbox row's target when the payload does not carry it.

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

        init(_ block: MovementBlock) {
            let m = block.movement
            id = m.id
            accountID = m.accountID
            sourceRecordID = m.sourceRecordID
            date = m.date.iso
            bookingDate = m.bookingDate?.iso
            amount = text(m.amount.amount)
            currency = m.amount.currency
            originalAmount = m.originalAmount.map { text($0.amount) }
            originalCurrency = m.originalAmount?.currency
            baseAmount = text(m.baseAmount.amount)
            baseCurrency = m.baseAmount.currency
            counterparty = m.counterparty
            description = m.description
            title = m.title
            status = m.status.rawValue
            origin = m.origin.rawValue
            review = m.review.rawValue
            transferWith = m.transferWith
            createdAt = m.createdAt
            splits = block.splits.map(SplitPayload.init)
            splitsVersion = block.splitsVersion
        }

        func block() throws -> MovementBlock {
            var original: Money?
            if let originalAmount, let originalCurrency {
                original = try money(originalAmount, originalCurrency)
            }
            let movement = Movement(
                id: id, accountID: accountID, sourceRecordID: sourceRecordID, date: try day(date),
                bookingDate: try bookingDate.map(day), amount: try money(amount, currency),
                originalAmount: original, baseAmount: try money(baseAmount, baseCurrency),
                counterparty: counterparty, description: description, title: title,
                status: try parse(status), origin: try parse(origin), review: try parse(review),
                mergedInto: nil, transferWith: transferWith, createdAt: createdAt)
            return MovementBlock(
                movement: movement, splits: try splits.map { try $0.split() },
                splitsVersion: splitsVersion)
        }
    }

    private struct SuggestionPayload: Codable {
        var kind: String
        var a: UUID
        var b: UUID

        init(_ dismissed: DismissedSuggestion) {
            kind = dismissed.kind.rawValue
            a = dismissed.a
            b = dismissed.b
        }

        func dismissed(id: UUID) throws -> DismissedSuggestion {
            DismissedSuggestion(id: id, kind: try parse(kind), a: a, b: b)
        }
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

        init(_ account: Account) {
            key = account.key
            name = account.name
            type = account.type.rawValue
            feed = account.feed.rawValue
            currency = account.currency
            connectionID = account.connectionID
            archivedAt = account.archivedAt
            isTracked = account.isTracked
        }

        func account(id: UUID) throws -> Account {
            Account(
                id: id, connectionID: connectionID, key: key, name: name, type: try parse(type),
                feed: try parse(feed), currency: currency, archivedAt: archivedAt,
                isTracked: isTracked ?? true)
        }
    }

    /// A typed or generated movement's facts. Splits travel in `Payload.splits`.
    private struct MovementPayload: Codable {
        var accountID: UUID
        var date: String
        var amount: String
        var currency: String
        /// Missing in rows written before foreign currencies: the amount was its own value.
        var baseAmount: String?
        var baseCurrency: String?
        var counterparty: String?
        var description: String
        var title: String?
        var review: String
        var createdAt: Date
        /// A generated half: the movement whose transfer it mirrors.
        var transferWith: UUID?

        init(_ m: Movement) {
            accountID = m.accountID
            date = m.date.iso
            amount = text(m.amount.amount)
            currency = m.amount.currency
            baseAmount = text(m.baseAmount.amount)
            baseCurrency = m.baseAmount.currency
            counterparty = m.counterparty
            description = m.description
            title = m.title
            review = m.review.rawValue
            createdAt = m.createdAt
            transferWith = m.transferWith
        }

        /// A typed movement has no bank facts: booked on its day, in its own currency. A
        /// generated one must say which movement it mirrors.
        func movement(id: UUID, generated: Bool) throws -> Movement {
            let date = try day(date)
            let amount = try money(amount, currency)
            let baseAmount =
                try self.baseAmount.map { try money($0, baseCurrency ?? currency) } ?? amount
            guard !generated || transferWith != nil else { throw corrupt }
            return Movement(
                id: id, accountID: accountID, sourceRecordID: nil, date: date, bookingDate: date,
                amount: amount, originalAmount: nil, baseAmount: baseAmount,
                counterparty: counterparty, description: description, title: title,
                status: .booked, origin: generated ? .generated : .manual,
                review: try parse(review), mergedInto: nil,
                transferWith: generated ? transferWith : nil, createdAt: createdAt)
        }
    }

    private struct SnapshotPayload: Codable {
        var accountID: UUID
        var amount: String
        var currency: String
        var observedAt: Date

        init(_ snapshot: BalanceSnapshot) {
            accountID = snapshot.accountID
            amount = text(snapshot.amount.amount)
            currency = snapshot.amount.currency
            observedAt = snapshot.observedAt
        }

        func snapshot(id: UUID) throws -> BalanceSnapshot {
            BalanceSnapshot(
                id: id, accountID: accountID, amount: try money(amount, currency), type: .booked,
                observedAt: observedAt)
        }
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

        init(_ rule: Rule) {
            position = rule.position
            text = rule.text
            accountID = rule.accountID
            direction = rule.direction.rawValue
            // `text` is a field here: the module's function needs its full name.
            amountMin = rule.amountMin.map { SpiccioliStore.text($0) }
            amountMax = rule.amountMax.map { SpiccioliStore.text($0) }
            kind = rule.kind.rawValue
            categoryID = rule.categoryID
            transferAccountID = rule.transferAccountID
            sure = rule.sure
        }

        func rule(id: UUID) throws -> Rule {
            Rule(
                id: id, position: position, text: text, accountID: accountID,
                direction: try parse(direction),
                amountMin: try amountMin.map { try required(decimal($0)) },
                amountMax: try amountMax.map { try required(decimal($0)) }, kind: try parse(kind),
                categoryID: categoryID, transferAccountID: transferAccountID, sure: sure)
        }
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
        // Optional: rows queued before transfers between currencies decode without it.
        var transferAmount: String?
        // Optional: rows queued before accrual decode without them.
        var accrualStart: String?
        var accrualMonths: Int?

        init(_ split: Split) {
            id = split.id
            amount = text(split.amount.amount)
            currency = split.amount.currency
            kind = split.kind?.rawValue
            classifiedBy = split.classifiedBy.rawValue
            categoryID = split.categoryID
            transferAccountID = split.transferAccountID
            advance = split.advance.map(AdvancePayload.init)
            allocations = split.allocations.map(AllocationPayload.init)
            personID = split.personID
            eventID = split.eventID
            transferAmount = split.transferAmount.map(text)
            accrualStart = split.accrual?.start.firstDay.iso
            accrualMonths = split.accrual?.months
        }

        func split() throws -> Split {
            Split(
                id: id, amount: try money(amount, currency), kind: try kind.map { try parse($0) },
                classifiedBy: try parse(classifiedBy), categoryID: categoryID,
                transferAccountID: transferAccountID, advance: try advance?.advance(),
                allocations: try (allocations ?? []).map { try $0.allocation() },
                personID: personID, eventID: eventID,
                transferAmount: try transferAmount.map { try required(decimal($0)) },
                accrual: try accrual())
        }

        private func accrual() throws -> Accrual? {
            guard let accrualStart else { return nil }
            return Accrual(
                start: CalendarMonth(containing: try day(accrualStart)),
                months: try required(accrualMonths))
        }
    }

    private struct AdvancePayload: Codable {
        var mode: String
        var parts: Int?
        var myPart: String?
        var currency: String?
        var closedOn: String?
        var debtors: [DebtorPayload]?

        init(_ advance: Advance) {
            switch advance.mode {
            case .equalSplit(let parts):
                mode = "equal_split"
                self.parts = parts
            case .myPart(let part):
                mode = "my_part"
                myPart = text(part.amount)
                currency = part.currency
            case .unknown:
                mode = "unknown"
            }
            closedOn = advance.closedOn?.iso
            debtors = advance.debtors.map(DebtorPayload.init)
        }

        func advance() throws -> Advance {
            let mode: Advance.Mode
            switch self.mode {
            case "equal_split": mode = .equalSplit(parts: try required(parts))
            case "my_part": mode = .myPart(try money(try required(myPart), try required(currency)))
            case "unknown": mode = .unknown
            default: throw corrupt
            }
            return Advance(
                mode: mode, closedOn: try closedOn.map(day),
                debtors: try (debtors ?? []).map { try $0.debtor() })
        }
    }

    private struct DebtorPayload: Codable {
        var personID: UUID
        var share: String?
        var currency: String?

        init(_ debtor: Debtor) {
            personID = debtor.personID
            share = debtor.share.map { text($0.amount) }
            currency = debtor.share?.currency
        }

        /// No share: an equal one. A share needs its currency.
        func debtor() throws -> Debtor {
            Debtor(personID: personID, share: try share.map { try money($0, required(currency)) })
        }
    }

    private struct AllocationPayload: Codable {
        var expenseSplitID: UUID
        var amount: String
        var currency: String

        init(_ allocation: RefundAllocation) {
            expenseSplitID = allocation.expenseSplitID
            amount = text(allocation.amount.amount)
            currency = allocation.amount.currency
        }

        func allocation() throws -> RefundAllocation {
            RefundAllocation(expenseSplitID: expenseSplitID, amount: try money(amount, currency))
        }
    }

    private struct EventPayload: Codable {
        var name: String
        var startDate: String?
        var endDate: String?
        var archivedAt: Date?

        init(_ event: Event) {
            name = event.name
            startDate = event.startDate?.iso
            endDate = event.endDate?.iso
            archivedAt = event.archivedAt
        }

        func event(id: UUID) throws -> Event {
            Event(
                id: id, name: name, startDate: try startDate.map(day),
                endDate: try endDate.map(day), archivedAt: archivedAt)
        }
    }

    private struct CategoryPayload: Codable {
        var parentID: UUID?
        var kind: String
        var key: String?
        var name: String?
        var position: Int
        var archivedAt: Date?
        // Optional: rows queued before v17 have neither.
        var symbol: String?
        var color: String?

        init(_ category: Category) {
            parentID = category.parentID
            kind = category.kind.rawValue
            key = category.key
            name = category.name
            position = category.position
            archivedAt = category.archivedAt
            symbol = category.symbol
            color = category.color
        }

        func category(id: UUID) throws -> Category {
            Category(
                id: id, parentID: parentID, kind: try parse(kind), key: key, name: name,
                position: position, archivedAt: archivedAt, symbol: symbol, color: color)
        }
    }
}

// --- reading a payload: anything missing or wrong in it makes the row corrupt -----------------

private let corrupt = StoreError.corrupt(column: "payload")

/// A value the payload must have.
private func required<T>(_ value: T?) throws -> T {
    guard let value else { throw corrupt }
    return value
}

/// An enum stored as its raw string.
private func parse<E: RawRepresentable<String>>(_ raw: String) throws -> E {
    try required(E(rawValue: raw))
}

private func money(_ amount: String, _ currency: String) throws -> Money {
    try required(try? Money(parsing: amount, currency: currency))
}

private func day(_ iso: String) throws -> CalendarDay {
    try required(try? CalendarDay(iso: iso))
}
