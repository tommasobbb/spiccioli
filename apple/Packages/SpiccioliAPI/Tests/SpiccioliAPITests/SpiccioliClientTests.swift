import Foundation
import HTTPTypes
import OpenAPIRuntime
import SpiccioliAPI
import SpiccioliCore
import Testing

/// Answers every request with the same canned response, and lets the test inspect the request.
private struct CannedTransport: ClientTransport {
    let status: Int
    let json: String
    var inspect: @Sendable (HTTPRequest) -> Void = { _ in }

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        inspect(request)
        var response = HTTPResponse(status: .init(code: status))
        response.headerFields[.contentType] = "application/json"
        return (response, HTTPBody(json))
    }
}

private func client(_ transport: CannedTransport) -> SpiccioliClient {
    SpiccioliClient(serverURL: URL(string: "http://localhost:8000")!, transport: transport)
}

private let movementJSON = """
    {
      "id": "019aa1c2-0000-7000-8000-000000000001",
      "account_id": "019aa1c2-0000-7000-8000-0000000000aa",
      "date": "2026-10-31",
      "booking_date": null,
      "amount": "-32.10",
      "currency": "EUR",
      "counterparty": null,
      "description": "ESSELUNGA MILANO",
      "title": null,
      "status": "pending",
      "review": "needs_review"
    }
    """

@Suite("SpiccioliClient")
struct SpiccioliClientTests {
    @Test func movementPageKeepsExactAmountsAndCalendarDays() async throws {
        let page = try await client(
            CannedTransport(
                status: 200, json: #"{"items": [\#(movementJSON)], "next_cursor": "abc"}"#)
        ).movements()

        let movement = try #require(page.items.first)
        #expect(movement.amount == (try Money(parsing: "-32.10", currency: "EUR")))
        #expect(movement.date == (try CalendarDay(iso: "2026-10-31")))
        #expect(movement.bookingDate == nil)
        #expect(movement.counterparty == nil)
        #expect(movement.status == .pending)
        #expect(movement.review == .needsReview)
        #expect(page.nextCursor == "abc")
    }

    @Test func movementsSendCursorAndAccount() async throws {
        let account = UUID(uuidString: "019AA1C2-0000-7000-8000-0000000000AA")!
        let transport = CannedTransport(status: 200, json: #"{"items": [], "next_cursor": null}"#) {
            request in
            let query = request.path ?? ""
            #expect(query.contains("cursor=abc"))
            #expect(query.contains("account_id=019aa1c2-0000-7000-8000-0000000000aa"))
        }

        let page = try await client(transport).movements(accountID: account, cursor: "abc")

        #expect(page.items.isEmpty)
        #expect(page.nextCursor == nil)
    }

    @Test func numericAmountBreaksTheContract() async {
        let json = movementJSON.replacingOccurrences(of: #""-32.10""#, with: "-32.1")

        await #expect(throws: APIError.self) {
            try await client(CannedTransport(status: 200, json: #"{"items": [\#(json)]}"#))
                .movements()
        }
    }

    @Test func serverErrorCarriesItsCode() async {
        let json = #"{"error": "bank_rate_limited", "detail": "too many requests"}"#

        await #expect(throws: APIError.server(status: 429, code: "bank_rate_limited")) {
            try await client(CannedTransport(status: 429, json: json))
                .sync(connectionID: UUID())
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
