import Foundation
import GRDB
import SpiccioliCore
import Testing

@testable import SpiccioliStore

/// A mutation and the JSON an earlier version of the app left for it in `outbox.payload`.
struct StoredMutation: Sendable, CustomTestStringConvertible {
    let name: String
    let kind: String
    let targetKind: String
    let json: String
    let mutation: Mutation

    var testDescription: String { name }
}

/// Edits already waiting on a device must read back after any change to the outbox code: the
/// JSON below is what the app wrote before, kept as is.
@Suite("Outbox: the stored payload format")
struct OutboxFormatTests {
    @Test(arguments: OutboxSamples.all)
    func aRowWrittenBeforeReadsBack(_ stored: StoredMutation) throws {
        let store = try LocalStore.inMemory()
        try store.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO outbox (id, target_kind, target_id, kind, payload)
                    VALUES (?, ?, ?, ?, ?)
                    """,
                arguments: [
                    stored.mutation.id, stored.targetKind, stored.mutation.target.id, stored.kind,
                    stored.json,
                ])
        }

        #expect(try store.pendingMutations() == [stored.mutation])
    }

    @Test(arguments: OutboxSamples.all)
    func aMutationWrittenNowReadsBack(_ stored: StoredMutation) throws {
        let store = try LocalStore.inMemory()
        try store.writer.write { db in try Outbox.enqueue(stored.mutation, db) }

        #expect(try store.pendingMutations() == [stored.mutation])
    }

    @Test func aPayloadWithAWrongValueIsCorrupt() throws {
        let store = try LocalStore.inMemory()
        try store.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO outbox (id, target_kind, target_id, kind, payload)
                    VALUES (?, 'movement', ?, 'set_review', '{"review":"maybe"}')
                    """,
                arguments: [OutboxSamples.id(90), OutboxSamples.id(91)])
        }

        #expect(throws: StoreError.corrupt(column: "payload")) {
            try store.pendingMutations()
        }
    }
}

extension Mutation.Target {
    fileprivate var id: UUID {
        switch self {
        case .movement(let id), .category(let id), .person(let id), .event(let id),
            .rule(let id), .account(let id), .balance(let id), .suggestion(let id):
            id
        case .preferences:  // one row: the outbox's fixed target
            UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        }
    }
}

/// One mutation of every kind, with every optional field set where it has one.
enum OutboxSamples {
    static func id(_ n: Int) -> UUID {
        UUID(uuidString: String(format: "01930000-0000-7000-8000-%012d", n))!
    }

    static func day(_ d: Int) -> CalendarDay { try! CalendarDay(year: 2026, month: 11, day: d) }

    static let created = Date(timeIntervalSinceReferenceDate: 800_000_000)
    static let archived = Date(timeIntervalSinceReferenceDate: 800_086_400)

    static let usd = try! Money(parsing: "-21.50", currency: "USD")

    static let expense = Split(
        id: id(10), amount: eur("-40.00"), kind: .expense, classifiedBy: .user,
        categoryID: id(11),
        advance: Advance(
            mode: .myPart(eur("15.00")), closedOn: day(20),
            debtors: [Debtor(personID: id(12), share: eur("10.00")), Debtor(personID: id(13))]),
        eventID: id(14))
    static let halves = Split(
        id: id(15), amount: eur("-30"), kind: .expense, classifiedBy: .auto,
        advance: Advance(mode: .equalSplit(parts: 3)))
    static let unknown = Split(
        id: id(16), amount: eur("-5"), kind: .expense, classifiedBy: .user,
        advance: Advance(mode: .unknown))
    static let refund = Split(
        id: id(17), amount: eur("25.00"), kind: .refund, classifiedBy: .user,
        allocations: [RefundAllocation(expenseSplitID: id(10), amount: eur("25.00"))],
        personID: id(12))
    static let transfer = Split(
        id: id(18), amount: eur("-100"), kind: .transfer, classifiedBy: .auto,
        transferAccountID: id(19))
    static let unclassified = Split(
        id: id(20), amount: eur("-1.20"), kind: nil, classifiedBy: .auto)

    static func manual(_ origin: Origin, transferWith: UUID?) -> MovementBlock {
        MovementBlock(
            movement: Movement(
                id: id(30), accountID: id(31), sourceRecordID: nil, date: day(18),
                bookingDate: day(18), amount: eur("-12.30"), originalAmount: nil,
                baseAmount: eur("-12.30"), counterparty: "Mercato", description: "Frutta",
                title: "Spesa", status: .booked, origin: origin, review: .seen, mergedInto: nil,
                transferWith: transferWith, createdAt: created),
            splits: [expense, unclassified], splitsVersion: 7)
    }

    static let survivor = MovementBlock(
        movement: Movement(
            id: id(40), accountID: id(41), sourceRecordID: id(42), date: day(10),
            bookingDate: day(11), amount: eur("-19.80"), originalAmount: usd,
            baseAmount: eur("-19.80"), counterparty: "Shop", description: "Ordine",
            title: "Regalo", status: .pending, origin: .source, review: .needsReview,
            mergedInto: nil, transferWith: id(43), createdAt: created),
        splits: [refund, transfer], splitsVersion: 3)
    static let merged = MovementBlock(
        movement: Movement(
            id: id(44), accountID: id(45), sourceRecordID: nil, date: day(12), bookingDate: nil,
            amount: eur("-19.80"), originalAmount: nil, baseAmount: eur("-19.80"),
            counterparty: nil, description: "Contanti", title: nil, status: .booked,
            origin: .manual, review: .new, mergedInto: nil, transferWith: nil,
            createdAt: archived),
        splits: [halves], splitsVersion: 2)

    static let all: [StoredMutation] = [
        stored(
            "set title", "set_title", "movement",
            #"{"title":"Pranzo"}"#,
            .setTitle(id: id(1), movementID: id(30), title: "Pranzo")),
        stored(
            "clear title", "set_title", "movement",
            #"{}"#,
            .setTitle(id: id(2), movementID: id(30), title: nil)),
        stored(
            "set review", "set_review", "movement",
            #"{"review":"needs_review"}"#,
            .setReview(id: id(3), movementID: id(30), review: .needsReview)),
        stored(
            "replace splits", "replace_splits", "movement",
            #"""
            {
              "splits": [
                {
                  "advance": {
                    "myPart": "15",
                    "currency": "EUR",
                    "closedOn": "2026-11-20",
                    "mode": "my_part",
                    "debtors": [
                      {
                        "currency": "EUR",
                        "share": "10",
                        "personID": "01930000-0000-7000-8000-000000000012"
                      },
                      {
                        "personID": "01930000-0000-7000-8000-000000000013"
                      }
                    ]
                  },
                  "id": "01930000-0000-7000-8000-000000000010",
                  "categoryID": "01930000-0000-7000-8000-000000000011",
                  "currency": "EUR",
                  "allocations": [],
                  "eventID": "01930000-0000-7000-8000-000000000014",
                  "classifiedBy": "user",
                  "amount": "-40",
                  "kind": "expense"
                },
                {
                  "advance": {
                    "mode": "equal_split",
                    "parts": 3,
                    "debtors": []
                  },
                  "id": "01930000-0000-7000-8000-000000000015",
                  "currency": "EUR",
                  "allocations": [],
                  "classifiedBy": "auto",
                  "amount": "-30",
                  "kind": "expense"
                },
                {
                  "advance": {
                    "mode": "unknown",
                    "debtors": []
                  },
                  "id": "01930000-0000-7000-8000-000000000016",
                  "currency": "EUR",
                  "allocations": [],
                  "classifiedBy": "user",
                  "amount": "-5",
                  "kind": "expense"
                },
                {
                  "id": "01930000-0000-7000-8000-000000000017",
                  "currency": "EUR",
                  "allocations": [
                    {
                      "currency": "EUR",
                      "expenseSplitID": "01930000-0000-7000-8000-000000000010",
                      "amount": "25"
                    }
                  ],
                  "personID": "01930000-0000-7000-8000-000000000012",
                  "classifiedBy": "user",
                  "amount": "25",
                  "kind": "refund"
                },
                {
                  "id": "01930000-0000-7000-8000-000000000018",
                  "currency": "EUR",
                  "allocations": [],
                  "classifiedBy": "auto",
                  "transferAccountID": "01930000-0000-7000-8000-000000000019",
                  "amount": "-100",
                  "kind": "transfer"
                },
                {
                  "amount": "-1.2",
                  "id": "01930000-0000-7000-8000-000000000020",
                  "currency": "EUR",
                  "allocations": [],
                  "classifiedBy": "auto"
                }
              ],
              "baseSplitsVersion": 9
            }
            """#,
            .replaceSplits(
                id: id(4), movementID: id(30), baseSplitsVersion: 9,
                splits: [expense, halves, unknown, refund, transfer, unclassified])),
        stored(
            "upsert category", "upsert_category", "category",
            #"""
            {
              "category": {
                "key": "salary",
                "name": "Stipendio",
                "parentID": "01930000-0000-7000-8000-000000000051",
                "position": 2,
                "archivedAt": 800086400,
                "kind": "income"
              }
            }
            """#,
            .upsertCategory(
                id: id(5),
                category: Category(
                    id: id(50), parentID: id(51), kind: .income, key: "salary", name: "Stipendio",
                    position: 2, archivedAt: archived))),
        stored(
            "upsert category, no parent", "upsert_category", "category",
            #"{"category":{"position":0,"kind":"expense"}}"#,
            .upsertCategory(
                id: id(6),
                category: Category(
                    id: id(52), parentID: nil, kind: .expense, key: nil, name: nil, position: 0,
                    archivedAt: nil))),
        stored(
            "upsert category, chosen look", "upsert_category", "category",
            #"{"category":{"position":0,"kind":"expense","symbol":"basket","color":"mint"}}"#,
            .upsertCategory(
                id: id(6),
                category: Category(
                    id: id(52), parentID: nil, kind: .expense, key: nil, name: nil, position: 0,
                    archivedAt: nil, symbol: "basket", color: "mint"))),
        stored(
            "upsert person", "upsert_person", "person",
            #"{"name":"Giulia"}"#,
            .upsertPerson(id: id(7), person: Person(id: id(53), name: "Giulia"))),
        stored(
            "upsert event", "upsert_event", "event",
            #"""
            {
              "event": {
                "name": "Amsterdam",
                "startDate": "2026-11-01",
                "endDate": "2026-11-05",
                "archivedAt": 800086400
              }
            }
            """#,
            .upsertEvent(
                id: id(8),
                event: Event(
                    id: id(54), name: "Amsterdam", startDate: day(1), endDate: day(5),
                    archivedAt: archived))),
        stored(
            "upsert event, no dates", "upsert_event", "event",
            #"{"event":{"name":"Cucina"}}"#,
            .upsertEvent(id: id(9), event: Event(id: id(55), name: "Cucina"))),
        stored(
            "upsert rule", "upsert_rule", "rule",
            #"""
            {
              "rule": {
                "text": "esselunga",
                "amountMax": "200",
                "position": 3,
                "categoryID": "01930000-0000-7000-8000-000000000011",
                "sure": true,
                "direction": "outflow",
                "kind": "expense",
                "amountMin": "1.5",
                "accountID": "01930000-0000-7000-8000-000000000031"
              }
            }
            """#,
            .upsertRule(
                id: id(21),
                rule: Rule(
                    id: id(56), position: 3, text: "esselunga", accountID: id(31),
                    direction: .outflow, amountMin: Decimal(string: "1.5"),
                    amountMax: Decimal(string: "200"), kind: .expense, categoryID: id(11),
                    sure: true))),
        stored(
            "upsert rule, bare", "upsert_rule", "rule",
            #"""
            {
              "rule": {
                "kind": "transfer",
                "direction": "any",
                "transferAccountID": "01930000-0000-7000-8000-000000000019",
                "sure": false,
                "position": 0
              }
            }
            """#,
            .upsertRule(
                id: id(22),
                rule: Rule(
                    id: id(57), position: 0, text: nil, kind: .transfer,
                    transferAccountID: id(19)))),
        stored(
            "delete rule", "delete_rule", "rule", #"{}"#, .deleteRule(id: id(23), ruleID: id(56))),
        stored(
            "upsert account", "upsert_account", "account",
            #"""
            {
              "account": {
                "feed": "bank",
                "key": "main",
                "type": "current",
                "currency": "EUR",
                "connectionID": "01930000-0000-7000-8000-000000000058",
                "name": "Conto",
                "isTracked": false,
                "archivedAt": 800086400
              }
            }
            """#,
            .upsertAccount(
                id: id(24),
                account: Account(
                    id: id(31), connectionID: id(58), key: "main", name: "Conto", type: .current,
                    feed: .bank, currency: "EUR", archivedAt: archived, isTracked: false))),
        stored(
            "upsert manual movement", "upsert_manual_movement", "movement",
            #"""
            {
              "splits": [
                {
                  "advance": {
                    "myPart": "15",
                    "currency": "EUR",
                    "closedOn": "2026-11-20",
                    "mode": "my_part",
                    "debtors": [
                      {
                        "currency": "EUR",
                        "share": "10",
                        "personID": "01930000-0000-7000-8000-000000000012"
                      },
                      {
                        "personID": "01930000-0000-7000-8000-000000000013"
                      }
                    ]
                  },
                  "id": "01930000-0000-7000-8000-000000000010",
                  "categoryID": "01930000-0000-7000-8000-000000000011",
                  "currency": "EUR",
                  "allocations": [],
                  "eventID": "01930000-0000-7000-8000-000000000014",
                  "classifiedBy": "user",
                  "amount": "-40",
                  "kind": "expense"
                },
                {
                  "amount": "-1.2",
                  "id": "01930000-0000-7000-8000-000000000020",
                  "currency": "EUR",
                  "allocations": [],
                  "classifiedBy": "auto"
                }
              ],
              "movement": {
                "createdAt": 800000000,
                "title": "Spesa",
                "currency": "EUR",
                "date": "2026-11-18",
                "description": "Frutta",
                "review": "seen",
                "amount": "-12.3",
                "counterparty": "Mercato",
                "accountID": "01930000-0000-7000-8000-000000000031"
              },
              "baseSplitsVersion": 7
            }
            """#,
            .upsertManualMovement(
                id: id(25), block: manual(.manual, transferWith: nil), baseSplitsVersion: 7)),
        stored(
            "upsert generated movement", "upsert_generated_movement", "movement",
            #"""
            {
              "splits": [
                {
                  "advance": {
                    "myPart": "15",
                    "currency": "EUR",
                    "closedOn": "2026-11-20",
                    "mode": "my_part",
                    "debtors": [
                      {
                        "currency": "EUR",
                        "share": "10",
                        "personID": "01930000-0000-7000-8000-000000000012"
                      },
                      {
                        "personID": "01930000-0000-7000-8000-000000000013"
                      }
                    ]
                  },
                  "id": "01930000-0000-7000-8000-000000000010",
                  "categoryID": "01930000-0000-7000-8000-000000000011",
                  "currency": "EUR",
                  "allocations": [],
                  "eventID": "01930000-0000-7000-8000-000000000014",
                  "classifiedBy": "user",
                  "amount": "-40",
                  "kind": "expense"
                },
                {
                  "amount": "-1.2",
                  "id": "01930000-0000-7000-8000-000000000020",
                  "currency": "EUR",
                  "allocations": [],
                  "classifiedBy": "auto"
                }
              ],
              "movement": {
                "createdAt": 800000000,
                "title": "Spesa",
                "currency": "EUR",
                "transferWith": "01930000-0000-7000-8000-000000000059",
                "date": "2026-11-18",
                "description": "Frutta",
                "review": "seen",
                "amount": "-12.3",
                "counterparty": "Mercato",
                "accountID": "01930000-0000-7000-8000-000000000031"
              },
              "baseSplitsVersion": 7
            }
            """#,
            .upsertGeneratedMovement(
                id: id(26), block: manual(.generated, transferWith: id(59)), baseSplitsVersion: 7)),
        stored(
            "delete movement", "delete_movement", "movement",
            #"{}"#,
            .deleteMovement(id: id(27), movementID: id(30))),
        stored(
            "add balance snapshot", "add_balance_snapshot", "balance",
            #"""
            {
              "snapshot": {
                "amount": "1234.56",
                "currency": "EUR",
                "observedAt": 800000000,
                "accountID": "01930000-0000-7000-8000-000000000031"
              }
            }
            """#,
            .addBalanceSnapshot(
                id: id(28),
                snapshot: BalanceSnapshot(
                    id: id(60), accountID: id(31), amount: eur("1234.56"), type: .booked,
                    observedAt: created))),
        stored(
            "merge movements", "merge_movements", "movement",
            #"{"survivorID":"01930000-0000-7000-8000-000000000040"}"#,
            .mergeMovements(id: id(29), survivorID: id(40), mergedID: id(44))),
        stored(
            "unmerge movements", "unmerge_movements", "movement",
            #"""
            {
              "survivor": {
                "bookingDate": "2026-11-11",
                "currency": "EUR",
                "id": "01930000-0000-7000-8000-000000000040",
                "splitsVersion": 3,
                "accountID": "01930000-0000-7000-8000-000000000041",
                "transferWith": "01930000-0000-7000-8000-000000000043",
                "originalAmount": "-21.5",
                "baseCurrency": "EUR",
                "amount": "-19.8",
                "createdAt": 800000000,
                "splits": [
                  {
                    "id": "01930000-0000-7000-8000-000000000017",
                    "currency": "EUR",
                    "allocations": [
                      {
                        "currency": "EUR",
                        "expenseSplitID": "01930000-0000-7000-8000-000000000010",
                        "amount": "25"
                      }
                    ],
                    "personID": "01930000-0000-7000-8000-000000000012",
                    "classifiedBy": "user",
                    "amount": "25",
                    "kind": "refund"
                  },
                  {
                    "id": "01930000-0000-7000-8000-000000000018",
                    "currency": "EUR",
                    "allocations": [],
                    "classifiedBy": "auto",
                    "transferAccountID": "01930000-0000-7000-8000-000000000019",
                    "amount": "-100",
                    "kind": "transfer"
                  }
                ],
                "title": "Regalo",
                "date": "2026-11-10",
                "baseAmount": "-19.8",
                "counterparty": "Shop",
                "origin": "source",
                "sourceRecordID": "01930000-0000-7000-8000-000000000042",
                "status": "pending",
                "originalCurrency": "USD",
                "description": "Ordine",
                "review": "needs_review"
              },
              "merged": {
                "currency": "EUR",
                "id": "01930000-0000-7000-8000-000000000044",
                "splitsVersion": 2,
                "accountID": "01930000-0000-7000-8000-000000000045",
                "createdAt": 800086400,
                "baseCurrency": "EUR",
                "amount": "-19.8",
                "splits": [
                  {
                    "id": "01930000-0000-7000-8000-000000000015",
                    "classifiedBy": "auto",
                    "kind": "expense",
                    "currency": "EUR",
                    "amount": "-30",
                    "advance": {
                      "mode": "equal_split",
                      "parts": 3,
                      "debtors": []
                    },
                    "allocations": []
                  }
                ],
                "date": "2026-11-12",
                "baseAmount": "-19.8",
                "origin": "manual",
                "status": "booked",
                "description": "Contanti",
                "review": "new"
              },
              "baseSplitsVersion": 3
            }
            """#,
            .unmergeMovements(id: id(32), survivor: survivor, merged: merged, baseSplitsVersion: 3)),
        stored(
            "dismiss suggestion", "dismiss_suggestion", "suggestion",
            #"""
            {
              "suggestion": {
                "a": "01930000-0000-7000-8000-000000000040",
                "b": "01930000-0000-7000-8000-000000000044",
                "kind": "refund"
              }
            }
            """#,
            .dismissSuggestion(
                id: id(33),
                dismissed: DismissedSuggestion(id: id(61), kind: .refund, a: id(40), b: id(44)))),
        stored(
            "link transfer", "link_transfer", "movement",
            #"{"linkedWith":"01930000-0000-7000-8000-000000000043"}"#,
            .linkTransfer(id: id(34), a: id(40), b: id(43))),
        stored(
            "unlink transfer", "unlink_transfer", "movement",
            #"{"linkedWith":"01930000-0000-7000-8000-000000000043"}"#,
            .unlinkTransfer(id: id(35), a: id(40), b: id(43))),
        // Written before advances, allocations, people and events existed.
        stored(
            "replace splits, oldest", "replace_splits", "movement",
            #"""
            {
              "baseSplitsVersion": 1,
              "splits": [
                {
                  "id": "01930000-0000-7000-8000-000000000020",
                  "amount": "-1.2",
                  "currency": "EUR",
                  "classifiedBy": "auto"
                }
              ]
            }
            """#,
            .replaceSplits(
                id: id(36), movementID: id(30), baseSplitsVersion: 1, splits: [unclassified])),
        // Written before an account could be left out of the totals: tracked.
        stored(
            "upsert account, oldest", "upsert_account", "account",
            #"{"account":{"type":"cash","feed":"manual","currency":"EUR","name":"Contanti"}}"#,
            .upsertAccount(
                id: id(37),
                account: Account(
                    id: id(62), connectionID: nil, name: "Contanti", type: .cash, feed: .manual,
                    currency: "EUR"))),
        // A withdrawal abroad: what arrived on the dollar cash.
        stored(
            "replace splits, transfer between currencies", "replace_splits", "movement",
            #"""
            {
              "splits": [
                {
                  "id": "01930000-0000-7000-8000-000000000018",
                  "currency": "EUR",
                  "allocations": [],
                  "classifiedBy": "user",
                  "transferAccountID": "01930000-0000-7000-8000-000000000019",
                  "transferAmount": "100",
                  "amount": "-92.3",
                  "kind": "transfer"
                }
              ],
              "baseSplitsVersion": 0
            }
            """#,
            .replaceSplits(
                id: id(38), movementID: id(30), baseSplitsVersion: 0,
                splits: [
                    Split(
                        id: id(18), amount: eur("-92.30"), kind: .transfer, classifiedBy: .user,
                        transferAccountID: id(19), transferAmount: 100)
                ])),
        // The yearly car tax, counted on twelve months from March.
        stored(
            "replace splits, accrual", "replace_splits", "movement",
            #"""
            {
              "splits": [
                {
                  "id": "01930000-0000-7000-8000-000000000018",
                  "currency": "EUR",
                  "allocations": [],
                  "classifiedBy": "user",
                  "accrualStart": "2026-03-01",
                  "accrualMonths": 12,
                  "amount": "-145.37",
                  "kind": "expense"
                }
              ],
              "baseSplitsVersion": 0
            }
            """#,
            .replaceSplits(
                id: id(39), movementID: id(30), baseSplitsVersion: 0,
                splits: [
                    Split(
                        id: id(18), amount: eur("-145.37"), kind: .expense, classifiedBy: .user,
                        accrual: Accrual(
                            start: CalendarMonth(
                                containing: try! CalendarDay(year: 2026, month: 3, day: 1)),
                            months: 12))
                ])),
        stored(
            "set tracking start", "set_tracking_start", "preferences",
            #"{"trackingStart":"2026-12-01"}"#,
            .setTrackingStart(id: id(40), day: try! CalendarDay(year: 2026, month: 12, day: 1))),
        stored(
            "set tracking start, every movement", "set_tracking_start", "preferences", "{}",
            .setTrackingStart(id: id(41), day: nil)),
        stored(
            "set home cards", "set_home_cards", "preferences", #"{"homeCards":["spent","pace"]}"#,
            .setHomeCards(id: id(44), cards: ["spent", "pace"])),
        stored(
            "set home cards, the app's own choice", "set_home_cards", "preferences", "{}",
            .setHomeCards(id: id(45), cards: nil)),
        stored(
            "rename account", "rename_account", "account", #"{"name":"Revolut CHF"}"#,
            .renameAccount(id: id(42), accountID: id(63), name: "Revolut CHF")),
        stored(
            "rename account, default name", "rename_account", "account", "{}",
            .renameAccount(id: id(43), accountID: id(63), name: nil)),
    ]

    private static func stored(
        _ name: String, _ kind: String, _ targetKind: String, _ json: String, _ mutation: Mutation
    ) -> StoredMutation {
        StoredMutation(
            name: name, kind: kind, targetKind: targetKind, json: json, mutation: mutation)
    }
}
