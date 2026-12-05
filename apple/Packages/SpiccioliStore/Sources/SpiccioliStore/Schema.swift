import GRDB

// The device's tables mirror what the server syncs. They hold the server's truth only: edits not
// yet on the server live in `outbox` and are laid over the tables when reading (LocalStore).
//
// Money is two TEXT columns (exact decimal string + currency): SQLite REAL is floating point.
// Calendar days are TEXT "2026-10-31". Ids are UUIDs (GRDB stores them as 16-byte blobs).
// No foreign keys to accounts: a page of changes can bring a movement before its account
// (the account changed later, so it comes in a later page).
enum Schema {
    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.create(table: "connections") { t in
                t.primaryKey("id", .blob)
                t.column("institution", .text).notNull()
                t.column("country", .text).notNull()
                t.column("status", .text).notNull()
                t.column("expires_at", .datetime)
                t.column("last_synced_at", .datetime)
            }
            try db.create(table: "accounts") { t in
                t.primaryKey("id", .blob)
                t.column("connection_id", .blob)
                t.column("name", .text).notNull()
                t.column("type", .text).notNull()
                t.column("feed", .text).notNull()
                t.column("currency", .text).notNull()
            }
            try db.create(table: "balance_snapshots") { t in
                t.primaryKey("id", .blob)
                t.column("account_id", .blob).notNull().indexed()
                t.column("amount", .text).notNull()
                t.column("currency", .text).notNull()
                t.column("balance_type", .text).notNull()
                t.column("observed_at", .datetime).notNull()
            }
            try db.create(table: "movements") { t in
                t.primaryKey("id", .blob)
                t.column("account_id", .blob).notNull()
                t.column("source_record_id", .blob)
                t.column("date", .text).notNull()
                t.column("booking_date", .text)
                t.column("amount", .text).notNull()
                t.column("currency", .text).notNull()
                t.column("original_amount", .text)
                t.column("original_currency", .text)
                t.column("base_amount", .text).notNull()
                t.column("base_currency", .text).notNull()
                t.column("counterparty", .text)
                t.column("description", .text).notNull()
                t.column("title", .text)
                t.column("status", .text).notNull()
                t.column("origin", .text).notNull()
                t.column("review", .text).notNull()
                t.column("merged_into", .blob)
                t.column("transfer_with", .blob)
                t.column("created_at", .datetime).notNull()
                t.column("splits_version", .integer).notNull()
            }
            try db.create(index: "movements_on_date", on: "movements", columns: ["date", "id"])
            try db.create(table: "splits") { t in
                t.primaryKey("id", .blob)
                t.column("movement_id", .blob).notNull().indexed()
                    .references("movements", onDelete: .cascade)
                t.column("position", .integer).notNull()
                t.column("amount", .text).notNull()
                t.column("currency", .text).notNull()
                t.column("kind", .text)
                t.column("classified_by", .text).notNull()
            }
            // One row: the version of the last page applied ("since" for the next pull).
            try db.create(table: "sync_state") { t in
                t.primaryKey("id", .integer).check { $0 == 1 }
                t.column("last_version", .integer).notNull()
            }
            try db.execute(sql: "INSERT INTO sync_state (id, last_version) VALUES (1, 0)")
            // Edits waiting for the server, in the order they were made.
            try db.create(table: "outbox") { t in
                t.autoIncrementedPrimaryKey("seq")
                t.column("id", .blob).notNull().unique()
                t.column("movement_id", .blob).notNull()
                t.column("kind", .text).notNull()
                t.column("payload", .text).notNull()  // JSON, see OutboxPayload
            }
        }
        // Categories; splits point to one; the outbox edits categories too, not only movements.
        migrator.registerMigration("v2") { db in
            try db.create(table: "categories") { t in
                t.primaryKey("id", .blob)
                t.column("parent_id", .blob)
                t.column("kind", .text).notNull()
                t.column("key", .text)
                t.column("name", .text)
                t.column("position", .integer).notNull()
                t.column("archived_at", .datetime)
            }
            try db.alter(table: "splits") { t in
                t.add(column: "category_id", .blob)
            }
            try db.alter(table: "outbox") { t in
                t.rename(column: "movement_id", to: "target_id")
                // What target_id is: "movement" or "category".
                t.add(column: "target_kind", .text).notNull().defaults(to: "movement")
            }
        }
        // Classification rules: synced, run on the device only. Amounts are decimal TEXT.
        migrator.registerMigration("v3") { db in
            try db.create(table: "rules") { t in
                t.primaryKey("id", .blob)
                t.column("position", .integer).notNull()
                t.column("text", .text)
                t.column("account_id", .blob)
                t.column("direction", .text).notNull()
                t.column("amount_min", .text)
                t.column("amount_max", .text)
                t.column("kind", .text).notNull()
                t.column("category_id", .blob)
                t.column("sure", .boolean).notNull()
            }
        }
        // Accounts the server creates on its own (cash) have a key and no name; manual
        // accounts can be archived. SQLite cannot drop NOT NULL: the table is rebuilt.
        migrator.registerMigration("v4") { db in
            try db.create(table: "accounts_v4") { t in
                t.primaryKey("id", .blob)
                t.column("connection_id", .blob)
                t.column("key", .text)
                t.column("name", .text)
                t.column("type", .text).notNull()
                t.column("feed", .text).notNull()
                t.column("currency", .text).notNull()
                t.column("archived_at", .datetime)
            }
            try db.execute(
                sql: """
                    INSERT INTO accounts_v4 (id, connection_id, name, type, feed, currency)
                    SELECT id, connection_id, name, type, feed, currency FROM accounts
                    """)
            try db.drop(table: "accounts")
            try db.rename(table: "accounts_v4", to: "accounts")
        }
        // Transfers say which account the money went to; so do transfer rules.
        migrator.registerMigration("v5") { db in
            try db.alter(table: "splits") { t in
                t.add(column: "transfer_account_id", .blob)
            }
            try db.alter(table: "rules") { t in
                t.add(column: "transfer_account_id", .blob)
            }
        }
        // Suggestions I said no to (rule 7): the pair, smaller id first.
        migrator.registerMigration("v6") { db in
            try db.create(table: "dismissed_suggestions") { t in
                t.primaryKey("id", .blob)
                t.column("kind", .text).notNull()
                t.column("a", .blob).notNull()
                t.column("b", .blob).notNull()
            }
        }
        // A survivor says what was merged into it and what I had typed, to separate them.
        // The amount is in the movement's currency.
        migrator.registerMigration("v7") { db in
            try db.alter(table: "movements") { t in
                t.add(column: "merge_id", .blob)
                t.add(column: "merge_date", .text)
                t.add(column: "merge_amount", .text)
                t.add(column: "merge_counterparty", .text)
                t.add(column: "merge_description", .text)
            }
        }
        // Whose data this is (the server's user id), to drop it if another user signs in.
        migrator.registerMigration("v8") { db in
            try db.alter(table: "sync_state") { t in
                t.add(column: "owner_id", .blob)
            }
        }
        // An expense I paid for others too (advance: my part in the base currency), and the
        // expenses a refund pays back (allocations, in the base currency). Both travel inside
        // their split, so they go with it.
        migrator.registerMigration("v9") { db in
            try db.alter(table: "splits") { t in
                t.add(column: "advance_mode", .text)
                t.add(column: "advance_parts", .integer)
                t.add(column: "advance_my_part", .text)
                t.add(column: "advance_currency", .text)
                t.add(column: "advance_closed_on", .text)
            }
            try db.create(table: "refund_allocations") { t in
                t.column("refund_split_id", .blob).notNull()
                    .references("splits", onDelete: .cascade)
                t.column("position", .integer).notNull()
                t.column("expense_split_id", .blob).notNull().indexed()
                t.column("amount", .text).notNull()
                t.column("currency", .text).notNull()
                t.primaryKey(["refund_split_id", "expense_split_id"])
            }
        }
        // People (free names), who owes me on an advance (the share I wrote, base currency, or
        // none for an equal one) and who sent a refund. Debtors travel inside their split.
        migrator.registerMigration("v10") { db in
            try db.create(table: "people") { t in
                t.primaryKey("id", .blob)
                t.column("name", .text).notNull()
            }
            try db.create(table: "advance_debtors") { t in
                t.column("split_id", .blob).notNull().references("splits", onDelete: .cascade)
                t.column("position", .integer).notNull()
                t.column("person_id", .blob).notNull()
                t.column("share", .text)
                t.column("share_currency", .text)
                t.primaryKey(["split_id", "person_id"])
            }
            try db.alter(table: "splits") { t in
                t.add(column: "person_id", .blob)
            }
        }
        // Cash I don't follow: its withdrawals count as spent (Summary).
        migrator.registerMigration("v11") { db in
            try db.alter(table: "accounts") { t in
                t.add(column: "tracked", .boolean).notNull().defaults(to: true)
            }
        }
        // Events (a trip, a project) and the event an expense or a refund belongs to.
        migrator.registerMigration("v12") { db in
            try db.create(table: "events") { t in
                t.primaryKey("id", .blob)
                t.column("name", .text).notNull()
                t.column("start_date", .text)
                t.column("end_date", .text)
                t.column("archived_at", .datetime)
            }
            try db.alter(table: "splits") { t in
                t.add(column: "event_id", .blob)
            }
        }
        // What arrived on a manual account in another currency (its currency, so no column).
        migrator.registerMigration("v13") { db in
            try db.alter(table: "splits") { t in
                t.add(column: "transfer_amount", .text)
            }
        }
        // The months a split counts in (accrual): the first day of the first one, and how many.
        migrator.registerMigration("v14") { db in
            try db.alter(table: "splits") { t in
                t.add(column: "accrual_start", .text)
                t.add(column: "accrual_months", .integer)
            }
        }
        // My preferences, one row at most (the server makes it): the first payment day shown.
        migrator.registerMigration("v15") { db in
            try db.create(table: "preferences") { t in
                t.primaryKey("id", .blob)
                t.column("tracking_start", .text)
            }
        }
        // The cards of my Home, in order: a JSON list of texts (null = the app's own choice).
        migrator.registerMigration("v16") { db in
            try db.alter(table: "preferences") { t in
                t.add(column: "home_cards", .text)
            }
        }
        // The look the user chose for a category: SF Symbol and pastel names (null = default).
        migrator.registerMigration("v17") { db in
            try db.alter(table: "categories") { t in
                t.add(column: "symbol", .text)
                t.add(column: "color", .text)
            }
        }
        return migrator
    }
}
