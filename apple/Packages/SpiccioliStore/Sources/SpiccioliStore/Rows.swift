import Foundation
import GRDB
import SpiccioliCore

// Foundation also brings the Objective-C runtime's `Category`: a name declared in this module
// wins over both imports.
typealias Category = SpiccioliCore.Category

// Core values ↔ database rows. Written by hand so every column is explicit.

/// Why the store refused an edit. Public: screens explain some of them.
public enum StoreError: Error, Equatable, Sendable {
    /// A stored value that cannot be read back (never contains the value: it could be money).
    case corrupt(column: String)
    case movementNotFound
    case invalidSplits(SplitsError)
    case categoryNotFound
    case invalidCategory(CategoryError)
    case invalidClassification(ClassificationError)
    case ruleNotFound
    case invalidRule(RuleError)
    case accountNotFound
    /// Only manual accounts are edited on the device, with a name (or a key) and a fixed type.
    case invalidAccount
    case invalidManualMovement(ManualMovementError)
    case invalidTransfer(TransferError)
    case invalidAdvance(AdvanceError)
    /// A person or an event needs a name.
    case nameRequired
    case eventNotFound
    /// An event that ends before it starts.
    case invalidDates
    /// Nothing left to undo: every movement of the action changed since.
    case changedSince
}

extension Row {
    func value<T: DatabaseValueConvertible>(_ column: String) throws -> T {
        guard let value: T = self[column] else { throw StoreError.corrupt(column: column) }
        return value
    }

    func money(_ amountColumn: String, _ currencyColumn: String) throws -> Money {
        do {
            return try Money(parsing: try value(amountColumn), currency: try value(currencyColumn))
        } catch {
            throw StoreError.corrupt(column: amountColumn)
        }
    }

    func optionalMoney(_ amountColumn: String, _ currencyColumn: String) throws -> Money? {
        guard self[amountColumn] as String? != nil else { return nil }
        return try money(amountColumn, currencyColumn)
    }

    func optionalDecimal(_ column: String) throws -> Decimal? {
        guard let raw: String = self[column] else { return nil }
        guard let decimal = decimal(raw) else { throw StoreError.corrupt(column: column) }
        return decimal
    }

    func day(_ column: String) throws -> CalendarDay {
        do {
            return try CalendarDay(iso: try value(column))
        } catch {
            throw StoreError.corrupt(column: column)
        }
    }

    func optionalDay(_ column: String) throws -> CalendarDay? {
        guard self[column] as String? != nil else { return nil }
        return try day(column)
    }

    func mirror<E: RawRepresentable<String>>(_ column: String) throws -> E {
        guard let value = E(rawValue: try value(column)) else {
            throw StoreError.corrupt(column: column)
        }
        return value
    }

    func optionalMirror<E: RawRepresentable<String>>(_ column: String) throws -> E? {
        guard let raw: String = self[column] else { return nil }
        guard let value = E(rawValue: raw) else { throw StoreError.corrupt(column: column) }
        return value
    }
}

/// The exact decimal string ("-32.1"): never through Double.
func text(_ amount: Decimal) -> String { amount.description }

/// The inverse of `text(_:)`: a dot as separator, whatever the device's locale.
func decimal(_ text: String) -> Decimal? {
    Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))
}

extension Connection {
    init(row: Row) throws {
        self.init(
            id: try row.value("id"), institution: try row.value("institution"),
            country: try row.value("country"), status: try row.mirror("status"),
            expiresAt: row["expires_at"], lastSyncedAt: row["last_synced_at"])
    }

    func save(_ db: Database) throws {
        try db.execute(
            sql: """
                INSERT OR REPLACE INTO connections
                (id, institution, country, status, expires_at, last_synced_at)
                VALUES (?, ?, ?, ?, ?, ?)
                """,
            arguments: [id, institution, country, status.rawValue, expiresAt, lastSyncedAt])
    }
}

extension Account {
    init(row: Row) throws {
        self.init(
            id: try row.value("id"), connectionID: row["connection_id"], key: row["key"],
            name: row["name"], type: try row.mirror("type"), feed: try row.mirror("feed"),
            currency: try row.value("currency"), archivedAt: row["archived_at"],
            isTracked: try row.value("tracked"))
    }

    func save(_ db: Database) throws {
        try db.execute(
            sql: """
                INSERT OR REPLACE INTO accounts
                (id, connection_id, key, name, type, feed, currency, archived_at, tracked)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
            arguments: [
                id, connectionID, key, name, type.rawValue, feed.rawValue, currency, archivedAt,
                isTracked,
            ])
    }

    static func fetchAll(_ db: Database) throws -> [Account] {
        try Row.fetchAll(db, sql: "SELECT * FROM accounts").map(Account.init(row:))
    }
}

extension BalanceSnapshot {
    init(row: Row) throws {
        self.init(
            id: try row.value("id"), accountID: try row.value("account_id"),
            amount: try row.money("amount", "currency"), type: try row.mirror("balance_type"),
            observedAt: try row.value("observed_at"))
    }

    func save(_ db: Database) throws {
        try db.execute(
            sql: """
                INSERT OR REPLACE INTO balance_snapshots
                (id, account_id, amount, currency, balance_type, observed_at)
                VALUES (?, ?, ?, ?, ?, ?)
                """,
            arguments: [
                id, accountID, text(amount.amount), amount.currency, type.rawValue, observedAt,
            ])
    }

    static func fetchAll(_ db: Database) throws -> [BalanceSnapshot] {
        try Row.fetchAll(db, sql: "SELECT * FROM balance_snapshots").map(BalanceSnapshot.init(row:))
    }
}

extension Category {
    init(row: Row) throws {
        self.init(
            id: try row.value("id"), parentID: row["parent_id"], kind: try row.mirror("kind"),
            key: row["key"], name: row["name"], position: try row.value("position"),
            archivedAt: row["archived_at"], symbol: row["symbol"], color: row["color"])
    }

    func save(_ db: Database) throws {
        try db.execute(
            sql: """
                INSERT OR REPLACE INTO categories
                (id, parent_id, kind, key, name, position, archived_at, symbol, color)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
            arguments: [
                id, parentID, kind.rawValue, key, name, position, archivedAt, symbol, color,
            ])
    }

    static func fetchAll(_ db: Database) throws -> [Category] {
        try Row.fetchAll(db, sql: "SELECT * FROM categories").map(Category.init(row:))
    }
}

extension Rule {
    init(row: Row) throws {
        self.init(
            id: try row.value("id"), position: try row.value("position"), text: row["text"],
            accountID: row["account_id"], direction: try row.mirror("direction"),
            amountMin: try row.optionalDecimal("amount_min"),
            amountMax: try row.optionalDecimal("amount_max"), kind: try row.mirror("kind"),
            categoryID: row["category_id"], transferAccountID: row["transfer_account_id"],
            sure: try row.value("sure"))
    }

    func save(_ db: Database) throws {
        try db.execute(
            sql: """
                INSERT OR REPLACE INTO rules
                (id, position, text, account_id, direction, amount_min, amount_max, kind,
                 category_id, transfer_account_id, sure)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
            arguments: [
                id, position, text, accountID, direction.rawValue,
                amountMin.map(SpiccioliStore.text),
                amountMax.map(SpiccioliStore.text), kind.rawValue, categoryID, transferAccountID,
                sure,
            ])
    }

    static func fetchAll(_ db: Database) throws -> [Rule] {
        try Row.fetchAll(db, sql: "SELECT * FROM rules").map(Rule.init(row:))
    }
}

extension DismissedSuggestion {
    init(row: Row) throws {
        self.init(
            id: try row.value("id"), kind: try row.mirror("kind"), a: try row.value("a"),
            b: try row.value("b"))
    }

    func save(_ db: Database) throws {
        try db.execute(
            sql:
                "INSERT OR REPLACE INTO dismissed_suggestions (id, kind, a, b) VALUES (?, ?, ?, ?)",
            arguments: [id, kind.rawValue, a, b])
    }

    static func fetchAll(_ db: Database) throws -> [DismissedSuggestion] {
        try Row.fetchAll(db, sql: "SELECT * FROM dismissed_suggestions").map(
            DismissedSuggestion.init(row:))
    }
}

extension Movement {
    init(row: Row) throws {
        self.init(
            id: try row.value("id"), accountID: try row.value("account_id"),
            sourceRecordID: row["source_record_id"], date: try row.day("date"),
            bookingDate: try row.optionalDay("booking_date"),
            amount: try row.money("amount", "currency"),
            originalAmount: try row.optionalMoney("original_amount", "original_currency"),
            baseAmount: try row.money("base_amount", "base_currency"),
            counterparty: row["counterparty"], description: try row.value("description"),
            title: row["title"], status: try row.mirror("status"), origin: try row.mirror("origin"),
            review: try row.mirror("review"), mergedInto: row["merged_into"],
            transferWith: row["transfer_with"], createdAt: try row.value("created_at"),
            merge: try MergedPart(row: row))
    }
}

extension MergedPart {
    /// Nil when nothing is merged into the movement of this row.
    init?(row: Row) throws {
        guard let mergedID: UUID = row["merge_id"] else { return nil }
        self.init(
            mergedID: mergedID, date: try row.day("merge_date"),
            amount: try row.money("merge_amount", "currency"),
            counterparty: row["merge_counterparty"], description: try row.value("merge_description")
        )
    }
}

extension Accrual {
    /// Nil when the split of this row counts in the month of its payment.
    init?(row: Row) throws {
        guard let start = try row.optionalDay("accrual_start") else { return nil }
        guard let months: Int = row["accrual_months"] else {
            throw StoreError.corrupt(column: "accrual_months")
        }
        self.init(start: CalendarMonth(containing: start), months: months)
    }
}

extension Split {
    /// A split row, with the expenses it pays back if it is a refund and who owes me if it is
    /// an expense with an advance.
    init(row: Row, allocations: [RefundAllocation], debtors: [Debtor]) throws {
        self.init(
            id: try row.value("id"), amount: try row.money("amount", "currency"),
            kind: try row.optionalMirror("kind"), classifiedBy: try row.mirror("classified_by"),
            categoryID: row["category_id"], transferAccountID: row["transfer_account_id"],
            advance: try Advance(row: row, debtors: debtors), allocations: allocations,
            personID: row["person_id"], eventID: row["event_id"],
            transferAmount: try row.optionalDecimal("transfer_amount"),
            accrual: try Accrual(row: row))
    }

    func save(movementID: UUID, position: Int, _ db: Database) throws {
        let mode: String? =
            switch advance?.mode {
            case .equalSplit: "equal_split"
            case .myPart: "my_part"
            case .unknown: "unknown"
            case nil: nil
            }
        var parts: Int?
        var myPart: Money?
        switch advance?.mode {
        case .equalSplit(let n): parts = n
        case .myPart(let part): myPart = part
        case .unknown, nil: break
        }
        try db.execute(
            sql: """
                INSERT INTO splits
                (id, movement_id, position, amount, currency, kind, classified_by,
                 category_id, transfer_account_id, advance_mode, advance_parts, advance_my_part,
                 advance_currency, advance_closed_on, person_id, event_id, transfer_amount,
                 accrual_start, accrual_months)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
            arguments: [
                id, movementID, position, text(amount.amount), amount.currency, kind?.rawValue,
                classifiedBy.rawValue, categoryID, transferAccountID, mode, parts,
                myPart.map { text($0.amount) }, myPart?.currency, advance?.closedOn?.iso, personID,
                eventID, transferAmount.map(text), accrual?.start.firstDay.iso, accrual?.months,
            ])
        for (position, debtor) in (advance?.debtors ?? []).enumerated() {
            try db.execute(
                sql: """
                    INSERT INTO advance_debtors (split_id, position, person_id, share, share_currency)
                    VALUES (?, ?, ?, ?, ?)
                    """,
                arguments: [
                    id, position, debtor.personID, debtor.share.map { text($0.amount) },
                    debtor.share?.currency,
                ])
        }
        for (position, allocation) in allocations.enumerated() {
            try db.execute(
                sql: """
                    INSERT INTO refund_allocations
                    (refund_split_id, position, expense_split_id, amount, currency)
                    VALUES (?, ?, ?, ?, ?)
                    """,
                arguments: [
                    id, position, allocation.expenseSplitID, text(allocation.amount.amount),
                    allocation.amount.currency,
                ])
        }
    }
}

extension Advance {
    /// The advance columns of a split row and its debtors; nil when it has none.
    init?(row: Row, debtors: [Debtor]) throws {
        let mode: String? = row["advance_mode"]
        let closedOn = try row.optionalDay("advance_closed_on")
        switch mode {
        case nil:
            return nil
        case "equal_split":
            guard let parts: Int = row["advance_parts"] else {
                throw StoreError.corrupt(column: "advance_parts")
            }
            self.init(mode: .equalSplit(parts: parts), closedOn: closedOn, debtors: debtors)
        case "my_part":
            self.init(
                mode: .myPart(try row.money("advance_my_part", "advance_currency")),
                closedOn: closedOn, debtors: debtors)
        case "unknown":
            self.init(mode: .unknown, closedOn: closedOn, debtors: debtors)
        default:
            throw StoreError.corrupt(column: "advance_mode")
        }
    }
}

extension Debtor {
    init(row: Row) throws {
        let share: String? = row["share"]
        self.init(
            personID: try row.value("person_id"),
            share: share == nil ? nil : try row.money("share", "share_currency"))
    }

    /// The debtors of each split of `movementID` (of every movement when nil), in order, by
    /// split.
    static func fetchAll(_ db: Database, splitsOf movementID: UUID? = nil) throws
        -> [UUID: [Debtor]]
    {
        var sql = "SELECT d.* FROM advance_debtors d"
        var arguments: StatementArguments = []
        if let movementID {
            sql += " JOIN splits s ON s.id = d.split_id WHERE s.movement_id = ?"
            arguments = [movementID]
        }
        var debtors: [UUID: [Debtor]] = [:]
        for row in try Row.fetchAll(db, sql: sql + " ORDER BY d.position", arguments: arguments) {
            debtors[try row.value("split_id"), default: []].append(try Debtor(row: row))
        }
        return debtors
    }
}

extension Person {
    init(row: Row) throws {
        self.init(id: try row.value("id"), name: try row.value("name"))
    }

    func save(_ db: Database) throws {
        try db.execute(
            sql: "INSERT OR REPLACE INTO people (id, name) VALUES (?, ?)", arguments: [id, name])
    }

    static func fetchAll(_ db: Database) throws -> [Person] {
        try Row.fetchAll(db, sql: "SELECT * FROM people ORDER BY name, id").map(Person.init(row:))
    }
}

extension Preferences {
    init(row: Row) throws {
        let cards: String? = try row.value("home_cards")
        self.init(
            id: try row.value("id"), trackingStart: try row.optionalDay("tracking_start"),
            homeCards: try cards.map {
                try JSONDecoder().decode([String].self, from: Data($0.utf8))
            })
    }

    /// One row at most: the server's replaces whatever was there.
    func save(_ db: Database) throws {
        try db.execute(sql: "DELETE FROM preferences")
        try db.execute(
            sql: "INSERT INTO preferences (id, tracking_start, home_cards) VALUES (?, ?, ?)",
            arguments: [
                id, trackingStart?.iso,
                try homeCards.map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self) },
            ])
    }

    static func fetchOne(_ db: Database) throws -> Preferences? {
        try Row.fetchOne(db, sql: "SELECT * FROM preferences").map(Preferences.init(row:))
    }

    /// Mine, or empty ones: the server's row (and its id) comes with the next pull and replaces
    /// them.
    static func fetchOrNew(_ db: Database) throws -> Preferences {
        try fetchOne(db) ?? Preferences(id: UUID.v7())
    }
}

extension Event {
    init(row: Row) throws {
        self.init(
            id: try row.value("id"), name: try row.value("name"),
            startDate: try row.optionalDay("start_date"), endDate: try row.optionalDay("end_date"),
            archivedAt: row["archived_at"])
    }

    func save(_ db: Database) throws {
        try db.execute(
            sql: """
                INSERT OR REPLACE INTO events (id, name, start_date, end_date, archived_at)
                VALUES (?, ?, ?, ?, ?)
                """,
            arguments: [id, name, startDate?.iso, endDate?.iso, archivedAt])
    }

    static func fetchAll(_ db: Database) throws -> [Event] {
        try Row.fetchAll(db, sql: "SELECT * FROM events").map(Event.init(row:))
    }
}

extension RefundAllocation {
    init(row: Row) throws {
        self.init(
            expenseSplitID: try row.value("expense_split_id"),
            amount: try row.money("amount", "currency"))
    }

    /// The allocations of each refund split of `movementID` (of every movement when nil), in
    /// order, by refund split.
    static func fetchAll(_ db: Database, refundSplitsOf movementID: UUID? = nil) throws
        -> [UUID: [RefundAllocation]]
    {
        var sql = "SELECT a.* FROM refund_allocations a"
        var arguments: StatementArguments = []
        if let movementID {
            sql += " JOIN splits s ON s.id = a.refund_split_id WHERE s.movement_id = ?"
            arguments = [movementID]
        }
        var allocations: [UUID: [RefundAllocation]] = [:]
        for row in try Row.fetchAll(db, sql: sql + " ORDER BY a.position", arguments: arguments) {
            allocations[try row.value("refund_split_id"), default: []].append(
                try RefundAllocation(row: row))
        }
        return allocations
    }
}

extension MovementBlock {
    /// Writes the movement and replaces all its splits.
    func save(_ db: Database) throws {
        let m = movement
        try db.execute(
            sql: """
                INSERT INTO movements
                (id, account_id, source_record_id, date, booking_date, amount, currency,
                 original_amount, original_currency, base_amount, base_currency, counterparty,
                 description, title, status, origin, review, merged_into, transfer_with,
                 created_at, splits_version, merge_id, merge_date, merge_amount,
                 merge_counterparty, merge_description)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                 account_id = excluded.account_id, source_record_id = excluded.source_record_id,
                 date = excluded.date, booking_date = excluded.booking_date,
                 amount = excluded.amount, currency = excluded.currency,
                 original_amount = excluded.original_amount,
                 original_currency = excluded.original_currency,
                 base_amount = excluded.base_amount, base_currency = excluded.base_currency,
                 counterparty = excluded.counterparty, description = excluded.description,
                 title = excluded.title, status = excluded.status, origin = excluded.origin,
                 review = excluded.review, merged_into = excluded.merged_into,
                 transfer_with = excluded.transfer_with, created_at = excluded.created_at,
                 splits_version = excluded.splits_version, merge_id = excluded.merge_id,
                 merge_date = excluded.merge_date, merge_amount = excluded.merge_amount,
                 merge_counterparty = excluded.merge_counterparty,
                 merge_description = excluded.merge_description
                """,
            arguments: [
                m.id, m.accountID, m.sourceRecordID, m.date.iso, m.bookingDate?.iso,
                text(m.amount.amount), m.amount.currency, m.originalAmount.map { text($0.amount) },
                m.originalAmount?.currency, text(m.baseAmount.amount), m.baseAmount.currency,
                m.counterparty, m.description, m.title, m.status.rawValue, m.origin.rawValue,
                m.review.rawValue, m.mergedInto, m.transferWith, m.createdAt, splitsVersion,
                m.merge?.mergedID, m.merge?.date.iso, m.merge.map { text($0.amount.amount) },
                m.merge?.counterparty, m.merge?.description,
            ])
        // Their allocations and debtors go with them (foreign key, on delete cascade).
        try db.execute(sql: "DELETE FROM splits WHERE movement_id = ?", arguments: [m.id])
        for (position, split) in splits.enumerated() {
            try split.save(movementID: m.id, position: position, db)
        }
    }

    /// Every stored block, newest payment first, as the server last sent them.
    static func fetchAll(_ db: Database) throws -> [MovementBlock] {
        let allocations = try RefundAllocation.fetchAll(db)
        let debtors = try Debtor.fetchAll(db)
        var splits: [UUID: [Split]] = [:]
        for row in try Row.fetchAll(db, sql: "SELECT * FROM splits ORDER BY position") {
            let id: UUID = try row.value("id")
            let split = try Split(
                row: row, allocations: allocations[id] ?? [], debtors: debtors[id] ?? [])
            splits[try row.value("movement_id"), default: []].append(split)
        }
        return try Row.fetchAll(db, sql: "SELECT * FROM movements ORDER BY date DESC, id DESC")
            .map { row in
                let movement = try Movement(row: row)
                return MovementBlock(
                    movement: movement, splits: splits[movement.id] ?? [],
                    splitsVersion: try row.value("splits_version"))
            }
    }

    static func fetchOne(_ db: Database, id: UUID) throws -> MovementBlock? {
        guard
            let row = try Row.fetchOne(
                db, sql: "SELECT * FROM movements WHERE id = ?", arguments: [id])
        else { return nil }
        let allocations = try RefundAllocation.fetchAll(db, refundSplitsOf: id)
        let debtors = try Debtor.fetchAll(db, splitsOf: id)
        let splits = try Row.fetchAll(
            db, sql: "SELECT * FROM splits WHERE movement_id = ? ORDER BY position", arguments: [id]
        ).map { row in
            let splitID: UUID = try row.value("id")
            return try Split(
                row: row, allocations: allocations[splitID] ?? [], debtors: debtors[splitID] ?? [])
        }
        return MovementBlock(
            movement: try Movement(row: row), splits: splits,
            splitsVersion: try row.value("splits_version"))
    }
}
