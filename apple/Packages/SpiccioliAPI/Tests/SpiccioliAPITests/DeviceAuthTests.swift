import Foundation
import HTTPTypes
import OpenAPIRuntime
import SpiccioliAPI
import Synchronization
import Testing

/// Answers with `status` and `json`, and keeps the Authorization header it received.
private final class RecordingTransport: ClientTransport {
    let status: Int
    let json: String
    private let header = Mutex<String?>(nil)

    init(status: Int, json: String = "{}") {
        self.status = status
        self.json = json
    }

    var authorization: String? { header.withLock { $0 } }

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        header.withLock { $0 = request.headerFields[.authorization] }
        var response = HTTPResponse(status: .init(code: status))
        response.headerFields[.contentType] = "application/json"
        return (response, HTTPBody(json))
    }
}

/// Collects the tokens the client reported as refused.
private actor Refusals {
    private(set) var tokens: [String] = []
    func add(_ token: String) { tokens.append(token) }
}

private let server = URL(string: "http://localhost:8000")!
private let meJSON = #"{"user_id": "0190f5d6-0000-7000-8000-000000000001", "device": "iPhone"}"#
private let refusedJSON = #"{"error": "not_authenticated", "detail": "unknown or revoked token"}"#

@Suite("DeviceAuth")
struct DeviceAuthTests {
    @Test func everyRequestCarriesTheToken() async throws {
        let transport = RecordingTransport(status: 200, json: meJSON)
        let client = SpiccioliClient(serverURL: server, auth: .fixed("abc"), transport: transport)

        _ = try await client.me()

        #expect(transport.authorization == "Bearer abc")
    }

    @Test func withoutATokenNoHeaderIsSent() async throws {
        let transport = RecordingTransport(status: 200, json: meJSON)
        let client = SpiccioliClient(serverURL: server, transport: transport)

        _ = try await client.me()

        #expect(transport.authorization == nil)
    }

    @Test func meSaysWhoseTokenItIs() async throws {
        let client = SpiccioliClient(
            serverURL: server, auth: .fixed("abc"),
            transport: RecordingTransport(status: 200, json: meJSON))

        let me = try await client.me()

        #expect(me.userID == UUID(uuidString: "0190f5d6-0000-7000-8000-000000000001"))
        #expect(me.device == "iPhone")
    }

    @Test func aRefusedTokenIsReportedWithTheTokenThatWasSent() async {
        let refusals = Refusals()
        let auth = DeviceAuth(token: { "old" }, onRejected: { await refusals.add($0) })
        let client = SpiccioliClient(
            serverURL: server, auth: auth,
            transport: RecordingTransport(status: 401, json: refusedJSON))

        await #expect(throws: APIError.server(status: 401, code: "not_authenticated")) {
            try await client.accounts()
        }

        #expect(await refusals.tokens == ["old"])
    }

    @Test func otherErrorsAreNotARefusal() async {
        let refusals = Refusals()
        let auth = DeviceAuth(token: { "abc" }, onRejected: { await refusals.add($0) })
        let client = SpiccioliClient(
            serverURL: server, auth: auth, transport: RecordingTransport(status: 500))

        await #expect(throws: APIError.self) { try await client.accounts() }

        #expect(await refusals.tokens.isEmpty)
    }

    @Test func onlyA401IsUnauthorized() {
        #expect(APIError.server(status: 401, code: "not_authenticated").isUnauthorized)
        #expect(!APIError.server(status: 403, code: nil).isUnauthorized)
        #expect(!APIError.unreachable("offline").isUnauthorized)
    }

    @Test func aRefusedTokenIsWorthRetryingAfterSigningIn() {
        #expect(APIError.server(status: 401, code: "not_authenticated").isWorthRetrying)
    }

    @Test func signingOutExpectsNoContent() async throws {
        let client = SpiccioliClient(
            serverURL: server, auth: .fixed("abc"), transport: RecordingTransport(status: 204))

        try await client.signOut()
    }
}
