import Foundation
import HTTPTypes
import OpenAPIRuntime
import SpiccioliAPI
import SpiccioliCore
import Testing

// Foundation also brings the Objective-C runtime's `Category`: a name declared in this module
// wins over both imports.
typealias Category = SpiccioliCore.Category

/// Answers every request with the same canned response, and lets the test inspect the request.
private struct CannedTransport: ClientTransport {
    let status: Int
    let json: String
    var inspect: @Sendable (HTTPRequest) -> Void = { _ in }
    /// Keeps the request body, for tests that check what the client sent.
    var recorder: BodyRecorder?

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        inspect(request)
        if let recorder, let body {
            await recorder.record(try await String(collecting: body, upTo: 1024 * 1024))
        }
        var response = HTTPResponse(status: .init(code: status))
        response.headerFields[.contentType] = "application/json"
        return (response, HTTPBody(json))
    }
}

/// Fails every request with the same error, as URLSession does when the server is down.
private struct FailingTransport: ClientTransport {
    let error: URLError

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        throw error
    }
}

private actor BodyRecorder {
    private(set) var body: String?
    func record(_ body: String) { self.body = body }
}

/// A JSON object, to check fields without depending on key order.
private func jsonObject(_ text: String?) throws -> [String: Any] {
    let data = Data(try #require(text).utf8)
    return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
}

private func client(_ transport: CannedTransport) -> SpiccioliClient {
    SpiccioliClient(serverURL: URL(string: "http://localhost:8000")!, transport: transport)
}

@Suite("SpiccioliClient")
struct SpiccioliClientTests {
    @Test func numericAmountBreaksTheContract() async {
        let json = changesJSON.replacingOccurrences(of: #""-32.10""#, with: "-32.1")

        await #expect(throws: APIError.self) {
            try await client(CannedTransport(status: 200, json: json)).changes(since: 0, limit: 500)
        }
    }

    @Test func serverErrorCarriesItsCode() async {
        let json = #"{"error": "bank_rate_limited", "detail": "too many requests"}"#

        await #expect(throws: APIError.server(status: 429, code: "bank_rate_limited")) {
            try await client(CannedTransport(status: 429, json: json))
                .sync(connectionID: UUID())
        }
    }

    @Test func aSatispayFileGoesUpAsAFormPartAndTheCountsComeBack() async throws {
        let recorder = BodyRecorder()
        let json = #"{"new": 11, "updated": 1, "removed": 0, "skipped": 2}"#

        let summary = try await client(CannedTransport(status: 200, json: json, recorder: recorder))
            .importSatispay(Data("xlsx bytes".utf8))

        #expect(summary == ImportSummary(new: 11, updated: 1, removed: 0, skipped: 2))
        let sent = try #require(await recorder.body)
        #expect(sent.contains(#"name="file""#))
        #expect(sent.contains(#"filename="export.xlsx""#))  // without it FastAPI sees no file
        #expect(sent.contains("xlsx bytes"))
    }

    @Test func aFileTheServerCannotReadIsNotWorthSendingAgain() async {
        let json = #"{"error": "unsupported_file", "detail": "file is not a Satispay export"}"#

        await #expect(throws: APIError.server(status: 415, code: "unsupported_file")) {
            try await client(CannedTransport(status: 415, json: json)).importSatispay(Data())
        }
        #expect(!APIError.server(status: 415, code: "unsupported_file").isWorthRetrying)
        #expect(APIError.unreachable("offline").isWorthRetrying)
        #expect(APIError.server(status: 503, code: nil).isWorthRetrying)
    }

    @Test func aCallStoppedByItsCallerIsCancelledNotUnreachable() async {
        let transport = FailingTransport(error: URLError(.cancelled))
        await #expect(throws: APIError.cancelled) {
            try await SpiccioliClient(
                serverURL: URL(string: "http://localhost:8000")!, transport: transport
            ).connections()
        }
        let down = FailingTransport(error: URLError(.cannotConnectToHost))
        do {
            _ = try await SpiccioliClient(
                serverURL: URL(string: "http://localhost:8000")!, transport: down
            ).connections()
            Issue.record("A server that is down must fail the call")
        } catch {
            guard case APIError.unreachable = error else {
                Issue.record("Expected unreachable, got \(error)")
                return
            }
        }
    }

    @Test(arguments: [
        "2026-11-21T12:00:00Z", "2026-11-21T13:00:00+01:00", "2026-11-21T13:00:00.143000+01:00",
    ])
    func timestampsWithAndWithoutFractionsAreRead(timestamp: String) async throws {
        let json = """
            [{"id": "019aa1c2-0000-7000-8000-000000000002", "institution": "Fake Bank",
              "country": "IT", "status": "active", "consent": "expiring_soon",
              "expires_at": "\(timestamp)", "last_synced_at": null}]
            """

        let connection = try #require(
            try await client(CannedTransport(status: 200, json: json)).connections().first)

        let expected = Date(timeIntervalSince1970: 1_795_262_400)  // 2026-11-21T12:00:00Z
        #expect(abs(try #require(connection.expiresAt).timeIntervalSince(expected)) < 1)
        #expect(connection.consent == .expiringSoon)
        #expect(connection.lastSyncedAt == nil)
    }
}

// MARK: - Device sync

private let changesJSON = """
    {
      "until": 12, "has_more": true,
      "connections": [{
        "id": "019aa1c2-0000-7000-8000-000000000002", "institution": "Fake Bank", "country": "IT",
        "status": "active", "expires_at": null, "last_synced_at": null,
        "version": 3, "deleted_at": null
      }],
      "accounts": [{
        "id": "019aa1c2-0000-7000-8000-0000000000aa",
        "connection_id": "019aa1c2-0000-7000-8000-000000000002",
        "name": "Conto", "type": "current", "feed": "bank", "currency": "EUR", "tracked": true,
        "version": 3, "deleted_at": null
      }],
      "balances": [{
        "id": "019aa1c2-0000-7000-8000-0000000000bb",
        "account_id": "019aa1c2-0000-7000-8000-0000000000aa",
        "amount": "1234.56", "currency": "EUR", "balance_type": "booked",
        "observed_at": "2026-11-21T12:00:00Z", "version": 3, "deleted_at": null
      }],
      "people": [], "events": [],
      "categories": [{
        "id": "019aa1c2-0000-7000-8000-0000000000e1", "parent_id": null, "kind": "expense",
        "key": "eating_out", "name": null, "position": 2, "archived_at": null,
        "version": 1, "deleted_at": null
      }, {
        "id": "019aa1c2-0000-7000-8000-0000000000e2",
        "parent_id": "019aa1c2-0000-7000-8000-0000000000e1", "kind": "expense",
        "key": null, "name": "Pizza", "position": 0, "archived_at": "2026-11-20T10:00:00Z",
        "symbol": "takeoutbag.and.cup.and.straw", "color": "peach",
        "version": 4, "deleted_at": null
      }],
      "rules": [{
        "id": "019aa1c2-0000-7000-8000-0000000000f1", "position": 0, "text": "Esselunga",
        "account_id": null, "direction": "outflow", "amount_min": "1.00", "amount_max": null,
        "kind": "expense", "category_id": "019aa1c2-0000-7000-8000-0000000000e1",
        "sure": true, "version": 5, "deleted_at": null
      }],
      "dismissed_suggestions": [{
        "id": "019aa1c2-0000-8000-8000-0000000000d1", "kind": "merge",
        "a": "019aa1c2-0000-7000-8000-000000000001", "b": "019aa1c2-0000-7000-8000-000000000009",
        "version": 6, "deleted_at": null
      }],
      "movements": [{
        "id": "019aa1c2-0000-7000-8000-000000000001",
        "account_id": "019aa1c2-0000-7000-8000-0000000000aa",
        "source_record_id": null, "date": "2026-10-31", "booking_date": "2026-11-02",
        "amount": "-32.10", "currency": "USD",
        "original_amount": "-30.00", "original_currency": "GBP",
        "base_amount": "-29.65", "base_currency": "EUR",
        "counterparty": null, "description": "ESSELUNGA", "title": "Spesa",
        "status": "booked", "origin": "source", "review": "seen",
        "merged_into": null, "transfer_with": null, "created_at": "2026-11-02T08:00:00Z",
        "merge": {
          "merged_id": "019aa1c2-0000-7000-8000-000000000008", "date": "2026-10-30",
          "amount": "-30.00", "counterparty": "Cena", "description": ""
        },
        "splits": [
          {"id": "019aa1c2-0000-7000-8000-0000000000c1", "amount": "-30.00", "currency": "USD",
           "kind": "expense", "classified_by": "user",
           "category_id": "019aa1c2-0000-7000-8000-0000000000e2", "allocations": []},
          {"id": "019aa1c2-0000-7000-8000-0000000000c2", "amount": "-2.10", "currency": "USD",
           "kind": null, "classified_by": "user", "allocations": []}
        ],
        "splits_version": 11, "version": 12, "deleted_at": null
      }, {
        "id": "019aa1c2-0000-7000-8000-000000000009",
        "account_id": "019aa1c2-0000-7000-8000-0000000000aa",
        "source_record_id": null, "date": "2026-10-30", "booking_date": null,
        "amount": "-5.00", "currency": "USD", "original_amount": null, "original_currency": null,
        "base_amount": "-4.62", "base_currency": "EUR", "counterparty": null,
        "description": "BAR", "title": null, "status": "pending", "origin": "source",
        "review": "new", "merged_into": null, "transfer_with": null,
        "created_at": "2026-11-01T08:00:00Z", "splits": [
          {"id": "019aa1c2-0000-7000-8000-0000000000c3", "amount": "-5.00", "currency": "USD",
           "kind": "transfer", "classified_by": "user",
           "transfer_account_id": "019aa1c2-0000-7000-8000-0000000000ab",
           "allocations": []}
        ], "splits_version": 0,
        "version": 12, "deleted_at": "2026-11-21T12:00:00Z"
      }]
    }
    """

@Suite("SpiccioliClient device sync")
struct SpiccioliClientSyncTests {
    @Test func aChangePageKeepsExactAmountsAndTheirCurrencies() async throws {
        let page = try await client(CannedTransport(status: 200, json: changesJSON))
            .changes(since: 0, limit: 500)

        #expect(page.until == 12)
        #expect(page.hasMore)
        #expect(page.connections.first?.value.institution == "Fake Bank")
        #expect(page.accounts.first?.value.feed == .bank)
        #expect(page.accounts.first?.value.isTracked == true)
        #expect(
            page.balances.first?.value.amount == (try Money(parsing: "1234.56", currency: "EUR")))
        let block = try #require(page.movements.first)
        #expect(block.version == 12)
        #expect(block.deletedAt == nil)
        #expect(block.value.splitsVersion == 11)
        let movement = block.value.movement
        #expect(movement.amount == (try Money(parsing: "-32.10", currency: "USD")))
        #expect(movement.originalAmount == (try Money(parsing: "-30.00", currency: "GBP")))
        #expect(movement.baseAmount == (try Money(parsing: "-29.65", currency: "EUR")))
        #expect(movement.bookingDate == (try CalendarDay(iso: "2026-11-02")))
        #expect(movement.title == "Spesa")
        #expect(movement.review == .seen)
        #expect(
            block.value.splits.map(\.amount) == [
                try Money(parsing: "-30.00", currency: "USD"),
                try Money(parsing: "-2.10", currency: "USD"),
            ])
        #expect(block.value.splits.map(\.kind) == [.expense, nil])
        #expect(
            block.value.splits.map(\.categoryID) == [
                UUID(uuidString: "019aa1c2-0000-7000-8000-0000000000e2"), nil,
            ])
    }

    @Test func categoriesKeepTheirKeyOrName() async throws {
        let page = try await client(CannedTransport(status: 200, json: changesJSON))
            .changes(since: 0, limit: 500)

        let categories = page.categories.map(\.value)
        #expect(categories.map(\.key) == ["eating_out", nil])
        #expect(categories.map(\.name) == [nil, "Pizza"])
        #expect(categories[1].parentID == categories[0].id)
        #expect(categories.map(\.isArchived) == [false, true])
        #expect(categories.map(\.symbol) == [nil, "takeoutbag.and.cup.and.straw"])
        #expect(categories.map(\.color) == [nil, "peach"])
        #expect(page.categories.map(\.version) == [1, 4])
    }

    @Test func aCategoryIsPushedWhole() async throws {
        let recorder = BodyRecorder()
        let parent = UUID(uuidString: "019AA1C2-0000-7000-8000-0000000000E1")!
        let pizza = Category(
            id: UUID(), parentID: parent, kind: .expense, key: nil, name: "Pizza", position: 3,
            archivedAt: Date(), symbol: "fork.knife", color: "peach")
        let split = Split(
            id: UUID(), amount: try Money(parsing: "-12.00", currency: "EUR"), kind: .expense,
            classifiedBy: .user, categoryID: pizza.id)
        let mutations: [Mutation] = [
            .upsertCategory(id: UUID(), category: pizza),
            .replaceSplits(id: UUID(), movementID: UUID(), baseSplitsVersion: 1, splits: [split]),
        ]
        let results = mutations.map { #"{"id": "\#($0.id)", "outcome": "applied"}"# }
        let transport = CannedTransport(
            status: 200, json: #"{"results": [\#(results.joined(separator: ","))]}"#,
            recorder: recorder)

        _ = try await client(transport).push(mutations)

        let sent = try #require(
            try jsonObject(await recorder.body)["mutations"] as? [[String: Any]])
        #expect(sent[0]["type"] as? String == "upsert_category")
        #expect(sent[0]["category_id"] as? String == pizza.id.uuidString.lowercased())
        #expect(sent[0]["parent_id"] as? String == "019aa1c2-0000-7000-8000-0000000000e1")
        #expect(sent[0]["kind"] as? String == "expense")
        #expect(sent[0]["name"] as? String == "Pizza")
        #expect(sent[0]["position"] as? Int == 3)
        #expect(sent[0]["archived"] as? Bool == true)
        #expect(sent[0]["symbol"] as? String == "fork.knife")
        #expect(sent[0]["color"] as? String == "peach")
        let splits = try #require(sent[1]["splits"] as? [[String: Any]])
        #expect(splits.first?["category_id"] as? String == pizza.id.uuidString.lowercased())
    }

    @Test func rulesArriveWithTheirConditions() async throws {
        let page = try await client(CannedTransport(status: 200, json: changesJSON))
            .changes(since: 0, limit: 500)

        let rule = try #require(page.rules.first?.value)
        #expect(rule.text == "Esselunga")
        #expect(rule.direction == .outflow)
        #expect(rule.amountMin == Decimal(1))
        #expect(rule.amountMax == nil)
        #expect(rule.kind == .expense)
        #expect(rule.sure)
    }

    @Test func aRuleIsPushedWholeAndDeletedById() async throws {
        let recorder = BodyRecorder()
        let rule = Rule(
            id: UUID(), position: 2, text: "Bar", direction: .outflow,
            amountMin: Decimal(string: "1.2")!, amountMax: Decimal(3), kind: .expense, sure: true)
        let mutations: [Mutation] = [
            .upsertRule(id: UUID(), rule: rule), .deleteRule(id: UUID(), ruleID: rule.id),
        ]
        let results = mutations.map { #"{"id": "\#($0.id)", "outcome": "applied"}"# }
        let transport = CannedTransport(
            status: 200, json: #"{"results": [\#(results.joined(separator: ","))]}"#,
            recorder: recorder)

        _ = try await client(transport).push(mutations)

        let sent = try #require(
            try jsonObject(await recorder.body)["mutations"] as? [[String: Any]])
        #expect(sent[0]["type"] as? String == "upsert_rule")
        #expect(sent[0]["rule_id"] as? String == rule.id.uuidString.lowercased())
        #expect(sent[0]["amount_min"] as? String == "1.2")
        #expect(sent[0]["amount_max"] as? String == "3")
        #expect(sent[0]["direction"] as? String == "outflow")
        #expect(sent[0]["sure"] as? Bool == true)
        #expect(sent[0]["account_id"] == nil)
        #expect(sent[1]["type"] as? String == "delete_rule")
        #expect(sent[1]["rule_id"] as? String == rule.id.uuidString.lowercased())
    }

    @Test func typedMovementsAccountsCountsAndMergesArePushed() async throws {
        let recorder = BodyRecorder()
        let cash = Account(
            id: UUID(), connectionID: nil, key: "cash", name: nil, type: .cash, feed: .manual,
            currency: "EUR", isTracked: false)
        let block = try MovementBlock.typed(
            account: cash, date: try CalendarDay(iso: "2026-11-20"),
            amount: try Money(parsing: "-2.40", currency: "EUR"), baseCurrency: "EUR",
            counterparty: "Edicola", kind: .expense, category: nil)
        let snapshot = BalanceSnapshot(
            id: UUID(), accountID: cash.id, amount: try Money(parsing: "37.6", currency: "EUR"),
            type: .booked, observedAt: Date(timeIntervalSince1970: 1_700_000_000))
        let survivor = UUID()
        let merged = UUID()
        let mutations: [Mutation] = [
            .upsertAccount(id: UUID(), account: cash),
            .upsertManualMovement(id: UUID(), block: block, baseSplitsVersion: 0),
            .addBalanceSnapshot(id: UUID(), snapshot: snapshot),
            .mergeMovements(id: UUID(), survivorID: survivor, mergedID: merged),
            .deleteMovement(id: UUID(), movementID: block.id),
        ]
        let results = mutations.map { #"{"id": "\#($0.id)", "outcome": "applied"}"# }
        let transport = CannedTransport(
            status: 200, json: #"{"results": [\#(results.joined(separator: ","))]}"#,
            recorder: recorder)

        _ = try await client(transport).push(mutations)

        let sent = try #require(
            try jsonObject(await recorder.body)["mutations"] as? [[String: Any]])
        #expect(
            sent.map { $0["type"] as? String } == [
                "upsert_account", "upsert_manual_movement", "add_balance_snapshot",
                "merge_movements", "delete_movement",
            ])
        #expect(sent[0]["account_type"] as? String == "cash")
        #expect(sent[0]["name"] == nil)
        #expect(sent[0]["tracked"] as? Bool == false)
        #expect(sent[0]["currency"] as? String == "EUR")
        #expect(sent[1]["date"] as? String == "2026-11-20")
        #expect(sent[1]["amount"] as? String == "-2.4")
        #expect(sent[1]["account_id"] as? String == cash.id.uuidString.lowercased())
        #expect((sent[1]["splits"] as? [[String: Any]])?.first?["amount"] as? String == "-2.4")
        #expect(sent[2]["amount"] as? String == "37.6")
        #expect(sent[3]["survivor_id"] as? String == survivor.uuidString.lowercased())
        #expect(sent[3]["merged_id"] as? String == merged.uuidString.lowercased())
    }

    @Test func aTransferSaysWhereTheMoneyWent() async throws {
        let page = try await client(CannedTransport(status: 200, json: changesJSON))
            .changes(since: 0, limit: 500)

        let first = try #require(page.movements.first?.value.splits)
        let last = try #require(page.movements.last?.value.splits)
        #expect(first.map(\.transferAccountID) == [nil, nil])
        #expect(
            last.map(\.transferAccountID?.uuidString) == ["019AA1C2-0000-7000-8000-0000000000AB"])
        #expect(page.rules.first?.value.transferAccountID == nil)
    }

    @Test func aGeneratedHalfIsPushedWithTheMovementItMirrors() async throws {
        let recorder = BodyRecorder()
        let cash = Account(
            id: UUID(), connectionID: nil, key: "cash", name: nil, type: .cash, feed: .manual,
            currency: "EUR")
        let bank = UUID()
        var atm = try MovementBlock.typed(
            account: Account(
                id: bank, connectionID: UUID(), name: "Conto", type: .current, feed: .bank,
                currency: "EUR"),
            date: try CalendarDay(iso: "2026-11-20"),
            amount: try Money(parsing: "-200", currency: "EUR"), baseCurrency: "EUR",
            counterparty: "ATM",
            kind: .transfer, category: nil)
        atm.splits[0].transferAccountID = cash.id
        let half = Transfers.half(of: atm, split: atm.splits[0], on: cash)
        let rule = Rule(
            id: UUID(), position: 0, text: "prelievo", kind: .transfer,
            transferAccountID: cash.id)
        let mutations: [Mutation] = [
            .upsertGeneratedMovement(id: UUID(), block: half, baseSplitsVersion: 0),
            .upsertRule(id: UUID(), rule: rule),
        ]
        let results = mutations.map { #"{"id": "\#($0.id)", "outcome": "applied"}"# }
        let transport = CannedTransport(
            status: 200, json: #"{"results": [\#(results.joined(separator: ","))]}"#,
            recorder: recorder)

        _ = try await client(transport).push(mutations)

        let sent = try #require(
            try jsonObject(await recorder.body)["mutations"] as? [[String: Any]])
        let cashID = cash.id.uuidString.lowercased()
        #expect(sent[0]["type"] as? String == "upsert_generated_movement")
        #expect(sent[0]["transfer_with"] as? String == atm.id.uuidString.lowercased())
        #expect(sent[0]["account_id"] as? String == cashID)
        #expect(sent[0]["amount"] as? String == "200")
        let split = try #require((sent[0]["splits"] as? [[String: Any]])?.first)
        #expect(split["kind"] as? String == "transfer")
        #expect(split["transfer_account_id"] as? String == bank.uuidString.lowercased())
        #expect(sent[1]["transfer_account_id"] as? String == cashID)
    }

    @Test func aNoArrivesWithItsPair() async throws {
        let page = try await client(CannedTransport(status: 200, json: changesJSON))
            .changes(since: 0, limit: 500)

        let no = try #require(page.dismissedSuggestions.first?.value)
        #expect(no.kind == .merge)
        #expect(no.a == UUID(uuidString: "019aa1c2-0000-7000-8000-000000000001"))
        #expect(no.b == UUID(uuidString: "019aa1c2-0000-7000-8000-000000000009"))
    }

    @Test func aNoALinkAndAnUnlinkArePushed() async throws {
        let recorder = BodyRecorder()
        let suggestion = Suggestion(.transfer, UUID(), UUID())
        let mutations: [Mutation] = [
            .dismissSuggestion(id: UUID(), dismissed: suggestion.dismissed),
            .linkTransfer(id: UUID(), a: suggestion.a, b: suggestion.b),
            .unlinkTransfer(id: UUID(), a: suggestion.a, b: suggestion.b),
        ]
        let results = mutations.map { #"{"id": "\#($0.id)", "outcome": "applied"}"# }
        let transport = CannedTransport(
            status: 200, json: #"{"results": [\#(results.joined(separator: ","))]}"#,
            recorder: recorder)

        _ = try await client(transport).push(mutations)

        let sent = try #require(
            try jsonObject(await recorder.body)["mutations"] as? [[String: Any]])
        let (a, b) = (suggestion.a.uuidString.lowercased(), suggestion.b.uuidString.lowercased())
        #expect(
            sent.map { $0["type"] as? String } == [
                "dismiss_suggestion", "link_transfer", "unlink_transfer",
            ])
        #expect(sent[0]["suggestion_id"] as? String == suggestion.id.uuidString.lowercased())
        #expect(sent[0]["kind"] as? String == "transfer")
        #expect([sent[0]["a"], sent[0]["b"]].map { $0 as? String } == [a, b])
        #expect([sent[1]["a"], sent[1]["b"]].map { $0 as? String } == [a, b])
        #expect([sent[2]["a"], sent[2]["b"]].map { $0 as? String } == [a, b])
    }

    @Test func theTrackingStartArrivesAndIsPushed() async throws {
        let json = """
            {
              "until": 4, "has_more": false, "connections": [], "accounts": [], "balances": [],
              "categories": [], "people": [], "events": [], "rules": [],
              "dismissed_suggestions": [], "movements": [],
              "preferences": {"id": "019aa1c2-0000-7000-8000-0000000000b1",
                              "tracking_start": "2026-12-01", "version": 4}
            }
            """
        let page = try await client(CannedTransport(status: 200, json: json))
            .changes(since: 0, limit: 500)
        #expect(page.preferences?.value.trackingStart == (try CalendarDay(iso: "2026-12-01")))
        #expect(page.preferences?.version == 4)

        let recorder = BodyRecorder()
        let mutations: [Mutation] = [
            .setTrackingStart(id: UUID(), day: try CalendarDay(iso: "2026-12-01")),
            .setTrackingStart(id: UUID(), day: nil),
        ]
        let results = mutations.map { #"{"id": "\#($0.id)", "outcome": "applied"}"# }
        let transport = CannedTransport(
            status: 200, json: #"{"results": [\#(results.joined(separator: ","))]}"#,
            recorder: recorder)

        _ = try await client(transport).push(mutations)

        let sent = try #require(
            try jsonObject(await recorder.body)["mutations"] as? [[String: Any]])
        #expect(sent.map { $0["type"] as? String } == ["set_tracking_start", "set_tracking_start"])
        #expect(sent[0]["tracking_start"] as? String == "2026-12-01")
        #expect(sent[1]["tracking_start"] == nil)  // left out: every movement
    }

    @Test func theHomeCardsArriveAndArePushed() async throws {
        let json = """
            {
              "until": 4, "has_more": false, "connections": [], "accounts": [], "balances": [],
              "categories": [], "people": [], "events": [], "rules": [],
              "dismissed_suggestions": [], "movements": [],
              "preferences": {"id": "019aa1c2-0000-7000-8000-0000000000b1",
                              "tracking_start": null, "version": 4,
                              "home_cards": ["pace", "a card of the future"]}
            }
            """
        let page = try await client(CannedTransport(status: 200, json: json))
            .changes(since: 0, limit: 500)
        #expect(page.preferences?.value.homeCards == ["pace", "a card of the future"])

        let recorder = BodyRecorder()
        let mutations: [Mutation] = [
            .setHomeCards(id: UUID(), cards: ["spent", "pace"]),
            .setHomeCards(id: UUID(), cards: nil),
        ]
        let results = mutations.map { #"{"id": "\#($0.id)", "outcome": "applied"}"# }
        let transport = CannedTransport(
            status: 200, json: #"{"results": [\#(results.joined(separator: ","))]}"#,
            recorder: recorder)

        _ = try await client(transport).push(mutations)

        let sent = try #require(
            try jsonObject(await recorder.body)["mutations"] as? [[String: Any]])
        #expect(sent.map { $0["type"] as? String } == ["set_home_cards", "set_home_cards"])
        #expect(sent[0]["home_cards"] as? [String] == ["spent", "pace"])
        #expect(sent[1]["home_cards"] == nil)  // left out: the app's own choice
    }

    @Test func aPageWithoutPreferencesHasNone() async throws {
        let page = try await client(CannedTransport(status: 200, json: changesJSON))
            .changes(since: 0, limit: 500)

        #expect(page.preferences == nil)
    }

    @Test func aSurvivorSaysWhatItIsMergedWith() async throws {
        let page = try await client(CannedTransport(status: 200, json: changesJSON))
            .changes(since: 0, limit: 500)

        let merge = try #require(page.movements.first?.value.movement.merge)
        #expect(merge.mergedID == UUID(uuidString: "019aa1c2-0000-7000-8000-000000000008"))
        #expect(merge.amount == (try Money(parsing: "-30.00", currency: "USD")))
        #expect(merge.date == (try CalendarDay(iso: "2026-10-30")))
        #expect(merge.counterparty == "Cena")
        #expect(page.movements.last?.value.movement.merge == nil)
    }

    @Test func anUnmergeIsPushedWithBothBlocks() async throws {
        let recorder = BodyRecorder()
        let account = Account(
            id: UUID(), connectionID: UUID(), name: "Conto", type: .current, feed: .bank,
            currency: "EUR")
        let survivor = try MovementBlock.typed(
            account: account, date: try CalendarDay(iso: "2026-11-20"),
            amount: try Money(parsing: "-30.00", currency: "EUR"), baseCurrency: "EUR",
            counterparty: "Cena",
            kind: .expense, category: nil)
        var merged = survivor
        merged.movement = Movement(
            id: UUID(), accountID: account.id, sourceRecordID: UUID(),
            date: survivor.movement.date, bookingDate: nil,
            amount: try Money(parsing: "-33.00", currency: "EUR"), originalAmount: nil,
            baseAmount: try Money(parsing: "-33.00", currency: "EUR"), counterparty: nil,
            description: "POS", title: nil, status: .pending, origin: .source, review: .new,
            mergedInto: nil, transferWith: nil, createdAt: Date())
        merged.splits = [
            Split(
                id: UUID(), amount: try Money(parsing: "-33.00", currency: "EUR"), kind: nil,
                classifiedBy: .auto)
        ]
        let unmerge = Mutation.unmergeMovements(
            id: UUID(), survivor: survivor, merged: merged, baseSplitsVersion: 3)
        let transport = CannedTransport(
            status: 200, json: #"{"results": [{"id": "\#(unmerge.id)", "outcome": "applied"}]}"#,
            recorder: recorder)

        _ = try await client(transport).push([unmerge])

        let sent = try #require(
            try jsonObject(await recorder.body)["mutations"] as? [[String: Any]])
        #expect(sent.first?["type"] as? String == "unmerge_movements")
        #expect(sent.first?["survivor_id"] as? String == survivor.id.uuidString.lowercased())
        #expect(sent.first?["merged_id"] as? String == merged.id.uuidString.lowercased())
        #expect(sent.first?["base_splits_version"] as? Int == 3)
        let survivorSplits = try #require(sent.first?["survivor_splits"] as? [[String: Any]])
        let mergedSplits = try #require(sent.first?["merged_splits"] as? [[String: Any]])
        #expect(survivorSplits.map { $0["amount"] as? String } == ["-30"])
        #expect(mergedSplits.map { $0["amount"] as? String } == ["-33"])
    }

    @Test func aDeletedRowSaysWhen() async throws {
        let page = try await client(CannedTransport(status: 200, json: changesJSON))
            .changes(since: 0, limit: 500)

        let deleted = try #require(page.movements.last)
        #expect(deleted.deletedAt != nil)
        #expect(deleted.value.movement.originalAmount == nil)
    }

    @Test func changesSendSinceAndLimit() async throws {
        let transport = CannedTransport(status: 200, json: changesJSON) { request in
            let query = request.path ?? ""
            #expect(query.contains("since=7"))
            #expect(query.contains("limit=50"))
        }

        _ = try await client(transport).changes(since: 7, limit: 50)
    }

    @Test func aPushSendsTypedMutationsWithStringAmounts() async throws {
        let recorder = BodyRecorder()
        let movementID = UUID(uuidString: "019AA1C2-0000-7000-8000-000000000001")!
        let split = Split(
            id: UUID(), amount: try Money(parsing: "-32.10", currency: "EUR"), kind: nil,
            classifiedBy: .user)
        let mutations: [Mutation] = [
            .setTitle(id: UUID(), movementID: movementID, title: nil),
            .setReview(id: UUID(), movementID: movementID, review: .seen),
            .replaceSplits(
                id: UUID(), movementID: movementID, baseSplitsVersion: 11, splits: [split]),
        ]
        let results = mutations.map { #"{"id": "\#($0.id)", "outcome": "applied"}"# }
        let transport = CannedTransport(
            status: 200, json: #"{"results": [\#(results.joined(separator: ","))]}"#,
            recorder: recorder)

        _ = try await client(transport).push(mutations)

        let sent = try #require(
            try jsonObject(await recorder.body)["mutations"] as? [[String: Any]])
        #expect(
            sent.map { $0["type"] as? String } == ["set_title", "set_review", "replace_splits"])
        #expect(sent[0]["movement_id"] as? String == "019aa1c2-0000-7000-8000-000000000001")
        #expect(sent[1]["review"] as? String == "seen")
        #expect(sent[2]["base_splits_version"] as? Int == 11)
        let splits = try #require(sent[2]["splits"] as? [[String: Any]])
        #expect(splits.first?["amount"] as? String == "-32.1")
        #expect(splits.first?["classified_by"] as? String == "user")
    }

    @Test func pushResultsAreRead() async throws {
        let json = """
            {"results": [
              {"id": "019aa1c2-0000-7000-8000-0000000000d1", "outcome": "applied",
               "rejection": null, "splits_version": 13},
              {"id": "019aa1c2-0000-7000-8000-0000000000d2", "outcome": "conflict"},
              {"id": "019aa1c2-0000-7000-8000-0000000000d3", "outcome": "rejected",
               "rejection": "not_found"}
            ]}
            """

        let results = try await client(CannedTransport(status: 200, json: json)).push([])

        #expect(results.map(\.outcome) == [.applied, .conflict, .rejected])
        #expect(results[0].splitsVersion == 13)
        #expect(results[2].rejection == "not_found")
    }

    @Test func anUnknownOutcomeBreaksTheContract() async {
        let json =
            #"{"results": [{"id": "019aa1c2-0000-7000-8000-0000000000d1", "outcome": "maybe"}]}"#

        await #expect(throws: APIError.self) {
            try await client(CannedTransport(status: 200, json: json)).push([])
        }
    }
}

private let advancesJSON = """
    {
      "until": 3, "has_more": false, "connections": [], "accounts": [], "balances": [],
      "categories": [], "rules": [], "dismissed_suggestions": [],
      "people": [{"id": "019aa1c2-0000-7000-8000-0000000000e1", "name": "Marco", "version": 3,
                  "deleted_at": null}],
      "events": [{"id": "019aa1c2-0000-7000-8000-0000000000f1", "name": "Amsterdam",
                  "start_date": "2026-10-29", "end_date": null, "archived_at": null,
                  "version": 3, "deleted_at": null}],
      "movements": [{
        "id": "019aa1c2-0000-7000-8000-000000000001",
        "account_id": "019aa1c2-0000-7000-8000-0000000000aa",
        "source_record_id": null, "date": "2026-11-20", "booking_date": "2026-11-20",
        "amount": "75.00", "currency": "EUR", "original_amount": null, "original_currency": null,
        "base_amount": "75.00", "base_currency": "EUR", "counterparty": "Marco",
        "description": "", "title": null, "status": "booked", "origin": "source",
        "review": "seen", "merged_into": null, "transfer_with": null,
        "created_at": "2026-11-20T08:00:00Z", "splits": [
          {"id": "019aa1c2-0000-7000-8000-0000000000c1", "amount": "75.00", "currency": "EUR",
           "kind": "refund", "classified_by": "user", "advance": null,
           "person_id": "019aa1c2-0000-7000-8000-0000000000e1",
           "allocations": [
             {"expense_split_id": "019aa1c2-0000-7000-8000-0000000000c2", "amount": "75.00"}
           ]}
        ], "splits_version": 3, "version": 3, "deleted_at": null
      }, {
        "id": "019aa1c2-0000-7000-8000-000000000002",
        "account_id": "019aa1c2-0000-7000-8000-0000000000aa",
        "source_record_id": null, "date": "2026-10-30", "booking_date": "2026-10-30",
        "amount": "-100.00", "currency": "EUR", "original_amount": null,
        "original_currency": null, "base_amount": "-100.00", "base_currency": "EUR",
        "counterparty": "Trattoria", "description": "", "title": null, "status": "booked",
        "origin": "source", "review": "seen", "merged_into": null, "transfer_with": null,
        "created_at": "2026-10-30T20:00:00Z", "splits": [
          {"id": "019aa1c2-0000-7000-8000-0000000000c2", "amount": "-100.00",
           "currency": "EUR", "kind": "expense", "classified_by": "user",
           "advance": {"mode": "equal_split", "parts": 4, "my_part": null,
                       "closed_on": "2026-11-21",
                       "debtors": [{"person_id": "019aa1c2-0000-7000-8000-0000000000e1",
                                    "expected_share": null}]},
           "event_id": "019aa1c2-0000-7000-8000-0000000000f1",
           "accrual": {"start": "2026-10-01", "months": 3},
           "allocations": []}
        ], "splits_version": 2, "version": 3, "deleted_at": null
      }]
    }
    """

@Suite("SpiccioliClient advances and refunds")
struct SpiccioliClientAdvanceTests {
    @Test func anAdvanceAndARefundArriveWithTheirSplits() async throws {
        let page = try await client(CannedTransport(status: 200, json: advancesJSON))
            .changes(since: 0, limit: 500)

        let marco = UUID(uuidString: "019aa1c2-0000-7000-8000-0000000000e1")!
        #expect(page.people.map(\.value) == [Person(id: marco, name: "Marco")])
        let refund = try #require(page.movements.first?.value.splits.first)
        #expect(refund.personID == marco)
        #expect(
            refund.allocations == [
                RefundAllocation(
                    expenseSplitID: UUID(uuidString: "019aa1c2-0000-7000-8000-0000000000c2")!,
                    amount: try Money(parsing: "75.00", currency: "EUR"))
            ])
        let dinner = try #require(page.movements.last?.value.splits.first)
        #expect(
            dinner.advance
                == Advance(
                    mode: .equalSplit(parts: 4), closedOn: try CalendarDay(iso: "2026-11-21"),
                    debtors: [Debtor(personID: marco)])
        )
        #expect(dinner.allocations.isEmpty)
        let amsterdam = UUID(uuidString: "019aa1c2-0000-7000-8000-0000000000f1")!
        #expect(dinner.eventID == amsterdam)
        #expect(refund.eventID == nil)
        let october = CalendarMonth(containing: try CalendarDay(iso: "2026-10-01"))
        #expect(dinner.accrual == Accrual(start: october, months: 3))
        #expect(refund.accrual == nil)
        #expect(
            page.events.map(\.value) == [
                Event(
                    id: amsterdam, name: "Amsterdam", startDate: try CalendarDay(iso: "2026-10-29"))
            ])
    }

    @Test func anAdvanceAndAllocationsGoUpInsideTheirSplits() async throws {
        let recorder = BodyRecorder()
        let movementID = UUID()
        let expenseID = UUID(uuidString: "019AA1C2-0000-7000-8000-0000000000C2")!
        let dinner = Split(
            id: UUID(), amount: try Money(parsing: "-100", currency: "EUR"), kind: .expense,
            classifiedBy: .user,
            advance: Advance(mode: .myPart(try Money(parsing: "25.5", currency: "EUR"))))
        let refund = Split(
            id: UUID(), amount: try Money(parsing: "75", currency: "EUR"), kind: .refund,
            classifiedBy: .user,
            allocations: [
                RefundAllocation(
                    expenseSplitID: expenseID, amount: try Money(parsing: "74.5", currency: "EUR"))
            ])
        let mutations: [Mutation] = [
            .replaceSplits(
                id: UUID(), movementID: movementID, baseSplitsVersion: 1, splits: [dinner]),
            .replaceSplits(
                id: UUID(), movementID: movementID, baseSplitsVersion: 1, splits: [refund]),
        ]
        let results = mutations.map { #"{"id": "\#($0.id)", "outcome": "applied"}"# }
        let transport = CannedTransport(
            status: 200, json: #"{"results": [\#(results.joined(separator: ","))]}"#,
            recorder: recorder)

        _ = try await client(transport).push(mutations)

        let sent = try #require(
            try jsonObject(await recorder.body)["mutations"] as? [[String: Any]])
        let first = try #require((sent[0]["splits"] as? [[String: Any]])?.first)
        let advance = try #require(first["advance"] as? [String: Any])
        #expect(advance["mode"] as? String == "my_part")
        #expect(advance["my_part"] as? String == "25.5")
        #expect(first["allocations"] == nil)
        let second = try #require((sent[1]["splits"] as? [[String: Any]])?.first)
        let allocations = try #require(second["allocations"] as? [[String: Any]])
        #expect(
            allocations.first?["expense_split_id"] as? String == expenseID.uuidString.lowercased())
        #expect(allocations.first?["amount"] as? String == "74.5")
        #expect(second["advance"] == nil)
    }

    @Test func aPersonDebtorsAndASenderGoUp() async throws {
        let recorder = BodyRecorder()
        let marco = Person(id: UUID(), name: "Marco")
        let dinner = Split(
            id: UUID(), amount: try Money(parsing: "-100", currency: "EUR"), kind: .expense,
            classifiedBy: .user,
            advance: Advance(
                mode: .equalSplit(parts: 4),
                debtors: [
                    Debtor(personID: marco.id, share: try Money(parsing: "30", currency: "EUR"))
                ]))
        let refund = Split(
            id: UUID(), amount: try Money(parsing: "30", currency: "EUR"), kind: .refund,
            classifiedBy: .user, personID: marco.id)
        let mutations: [Mutation] = [
            .upsertPerson(id: UUID(), person: marco),
            .replaceSplits(id: UUID(), movementID: UUID(), baseSplitsVersion: 1, splits: [dinner]),
            .replaceSplits(id: UUID(), movementID: UUID(), baseSplitsVersion: 1, splits: [refund]),
        ]
        let results = mutations.map { #"{"id": "\#($0.id)", "outcome": "applied"}"# }
        let transport = CannedTransport(
            status: 200, json: #"{"results": [\#(results.joined(separator: ","))]}"#,
            recorder: recorder)

        _ = try await client(transport).push(mutations)

        let sent = try #require(
            try jsonObject(await recorder.body)["mutations"] as? [[String: Any]])
        let markedID = marco.id.uuidString.lowercased()
        #expect(sent[0]["type"] as? String == "upsert_person")
        #expect(sent[0]["person_id"] as? String == markedID)
        #expect(sent[0]["name"] as? String == "Marco")
        let expense = try #require((sent[1]["splits"] as? [[String: Any]])?.first)
        let advance = try #require(expense["advance"] as? [String: Any])
        let debtors = try #require(advance["debtors"] as? [[String: Any]])
        #expect(debtors.first?["person_id"] as? String == markedID)
        #expect(debtors.first?["expected_share"] as? String == "30")
        let paidBack = try #require((sent[2]["splits"] as? [[String: Any]])?.first)
        #expect(paidBack["person_id"] as? String == markedID)
    }

    @Test func anEventAndTheSplitInItGoUp() async throws {
        let recorder = BodyRecorder()
        let amsterdam = Event(
            id: UUID(), name: "Amsterdam", startDate: try CalendarDay(iso: "2026-10-29"),
            archivedAt: Date())
        let dinner = Split(
            id: UUID(), amount: try Money(parsing: "-100", currency: "EUR"), kind: .expense,
            classifiedBy: .user, eventID: amsterdam.id)
        let mutations: [Mutation] = [
            .upsertEvent(id: UUID(), event: amsterdam),
            .replaceSplits(id: UUID(), movementID: UUID(), baseSplitsVersion: 1, splits: [dinner]),
        ]
        let results = mutations.map { #"{"id": "\#($0.id)", "outcome": "applied"}"# }
        let transport = CannedTransport(
            status: 200, json: #"{"results": [\#(results.joined(separator: ","))]}"#,
            recorder: recorder)

        _ = try await client(transport).push(mutations)

        let sent = try #require(
            try jsonObject(await recorder.body)["mutations"] as? [[String: Any]])
        let markedID = amsterdam.id.uuidString.lowercased()
        #expect(sent[0]["type"] as? String == "upsert_event")
        #expect(sent[0]["event_id"] as? String == markedID)
        #expect(sent[0]["start_date"] as? String == "2026-10-29")
        #expect(sent[0]["end_date"] == nil)
        #expect(sent[0]["archived"] as? Bool == true)
        let expense = try #require((sent[1]["splits"] as? [[String: Any]])?.first)
        #expect(expense["event_id"] as? String == markedID)
        #expect(expense["accrual"] == nil)
    }

    @Test func anAccrualGoesUpInsideItsSplit() async throws {
        let recorder = BodyRecorder()
        let march = CalendarMonth(containing: try CalendarDay(iso: "2026-03-01"))
        let carTax = Split(
            id: UUID(), amount: try Money(parsing: "-145.37", currency: "EUR"), kind: .expense,
            classifiedBy: .user, accrual: Accrual(start: march, months: 12))
        let mutation = Mutation.replaceSplits(
            id: UUID(), movementID: UUID(), baseSplitsVersion: 1, splits: [carTax])
        let transport = CannedTransport(
            status: 200, json: #"{"results": [{"id": "\#(mutation.id)", "outcome": "applied"}]}"#,
            recorder: recorder)

        _ = try await client(transport).push([mutation])

        let sent = try #require(
            try jsonObject(await recorder.body)["mutations"] as? [[String: Any]])
        let split = try #require((sent[0]["splits"] as? [[String: Any]])?.first)
        let accrual = try #require(split["accrual"] as? [String: Any])
        #expect(accrual["start"] as? String == "2026-03-01")
        #expect(accrual["months"] as? Int == 12)
    }
}
