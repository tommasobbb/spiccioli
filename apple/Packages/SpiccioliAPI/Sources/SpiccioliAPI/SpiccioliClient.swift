import Foundation
import OpenAPIRuntime
import OpenAPIURLSession
import SpiccioliCore

/// The app's way to talk to the Spiccioli server. One method per endpoint, typed results.
///
/// Built on the client generated from openapi.json; it validates every answer (amounts, days,
/// ids) and turns every failure into an `APIError`.
public struct SpiccioliClient: Sendable {
    private let client: Client

    /// Every request carries the device token that `auth` gives (`Authorization: Bearer`).
    public init(serverURL: URL, auth: DeviceAuth) {
        self.init(serverURL: serverURL, auth: auth, transport: URLSessionTransport())
    }

    /// Tests pass a fake transport that answers with canned JSON.
    package init(
        serverURL: URL, auth: DeviceAuth = DeviceAuth(token: { nil }),
        transport: any ClientTransport
    ) {
        client = Client(
            serverURL: serverURL,
            configuration: Configuration(dateTranscoder: FlexibleISO8601DateTranscoder()),
            transport: transport,
            middlewares: [DeviceAuthMiddleware(auth: auth)]
        )
    }

    /// Whose token this is. A wrong or revoked token throws `.server(status: 401, ...)`.
    public func me() async throws(APIError) -> Me {
        switch try await call({ try await client.getMe() }) {
        case .ok(let ok): return try body({ try ok.body.json }).model()
        case .undocumented(let status, let payload): throw await serverError(status, payload)
        }
    }

    /// "Esci": the server stops accepting this device's token.
    public func signOut() async throws(APIError) {
        switch try await call({ try await client.signOut() }) {
        case .noContent: return
        case .undocumented(let status, let payload): throw await serverError(status, payload)
        }
    }

    /// Device sync: the rows changed after version `since`. Call again with `since: page.until`
    /// while `page.hasMore`.
    public func changes(since: Int64, limit: Int) async throws(APIError) -> ChangePage {
        let query = Operations.GetChanges.Input.Query(since: Int(since), limit: limit)
        switch try await call({ try await client.getChanges(query: query) }) {
        case .ok(let ok): return try body({ try ok.body.json }).model()
        case .unprocessableContent: throw .server(status: 422, code: "validation_error")
        case .undocumented(let status, let payload): throw await serverError(status, payload)
        }
    }

    /// Device sync: sends this device's edits, in order. One result per edit, same order.
    public func push(_ mutations: [Mutation]) async throws(APIError) -> [MutationResult] {
        let request = Components.Schemas.PushIn(mutations: mutations.map(\.payload))
        switch try await call({ try await client.pushChanges(body: .json(request)) }) {
        case .ok(let ok):
            var results: [MutationResult] = []
            for result in try body({ try ok.body.json }).results {
                results.append(try result.model())
            }
            return results
        case .unprocessableContent: throw .server(status: 422, code: "validation_error")
        case .undocumented(let status, let payload): throw await serverError(status, payload)
        }
    }

    public func connections() async throws(APIError) -> [BankConnection] {
        switch try await call({ try await client.listConnections() }) {
        case .ok(let ok):
            var result: [BankConnection] = []
            for connection in try body({ try ok.body.json }) {
                result.append(try connection.model())
            }
            return result
        case .undocumented(let status, let payload): throw await serverError(status, payload)
        }
    }

    public func accounts() async throws(APIError) -> [RemoteAccount] {
        switch try await call({ try await client.getAccounts() }) {
        case .ok(let ok):
            var result: [RemoteAccount] = []
            for account in try body({ try ok.body.json }) { result.append(try account.model()) }
            return result
        case .undocumented(let status, let payload): throw await serverError(status, payload)
        }
    }

    public func institutions(country: String = "IT") async throws(APIError) -> [BankInstitution] {
        switch try await call({ try await client.listInstitutions(query: .init(country: country)) })
        {
        case .ok(let ok): return try body({ try ok.body.json }).map { $0.model() }
        case .unprocessableContent: throw .server(status: 422, code: "validation_error")
        case .undocumented(let status, let payload): throw await serverError(status, payload)
        }
    }

    /// Starts connecting a bank: open the returned URL in a browser to give consent.
    public func connect(
        institution: String, country: String = "IT"
    ) async throws(APIError) -> BankAuthorization {
        let request = Components.Schemas.ConnectionCreate(
            institution: institution, country: country)
        switch try await call({ try await client.createConnection(body: .json(request)) }) {
        case .created(let created): return try body({ try created.body.json }).model()
        case .unprocessableContent: throw .server(status: 422, code: "validation_error")
        case .undocumented(let status, let payload): throw await serverError(status, payload)
        }
    }

    /// Renews the consent (about every 6 months). Accounts and movements are kept.
    public func reauthorize(connectionID: UUID) async throws(APIError) -> BankAuthorization {
        let path = Operations.Reauthorize.Input.Path(connectionId: connectionID.uuidString)
        switch try await call({ try await client.reauthorize(path: path) }) {
        case .ok(let ok): return try body({ try ok.body.json }).model()
        case .unprocessableContent: throw .server(status: 422, code: "validation_error")
        case .undocumented(let status, let payload): throw await serverError(status, payload)
        }
    }

    /// Pull to refresh. Counts toward the bank's limit of 4 fetches a day.
    public func sync(connectionID: UUID) async throws(APIError) -> SyncResult {
        let path = Operations.Sync.Input.Path(connectionId: connectionID.uuidString)
        switch try await call({ try await client.sync(path: path) }) {
        case .ok(let ok): return try body({ try ok.body.json }).model()
        case .unprocessableContent: throw .server(status: 422, code: "validation_error")
        case .undocumented(let status, let payload): throw await serverError(status, payload)
        }
    }

    /// Sends a Satispay export (.xlsx). The server makes the movements; they arrive with the next
    /// device sync. Sending the same file again is harmless.
    public func importSatispay(_ file: Data) async throws(APIError) -> ImportSummary {
        let part = Components.Schemas.BodyImportSatispay.file(
            .init(payload: .init(body: HTTPBody(file)), filename: "export.xlsx"))
        let form = MultipartBody([part])
        switch try await call({ try await client.importSatispay(body: .multipartForm(form)) }) {
        case .ok(let ok): return try body({ try ok.body.json }).model()
        case .unprocessableContent: throw .server(status: 422, code: "validation_error")
        case .undocumented(let status, let payload): throw await serverError(status, payload)
        }
    }

    /// With `purge` the bank's accounts and movements are removed too.
    public func disconnect(connectionID: UUID, purge: Bool = false) async throws(APIError) {
        let path = Operations.Disconnect.Input.Path(connectionId: connectionID.uuidString)
        switch try await call({
            try await client.disconnect(path: path, query: .init(purge: purge))
        }) {
        case .noContent: return
        case .unprocessableContent: throw .server(status: 422, code: "validation_error")
        case .undocumented(let status, let payload): throw await serverError(status, payload)
        }
    }
}

/// Runs a generated call; a thrown error means the server could not be reached or understood.
private func call<Output>(
    _ operation: () async throws -> Output
) async throws(APIError) -> Output {
    do {
        return try await operation()
    } catch let error as ClientError {
        throw isCancellation(error.underlyingError)
            ? .cancelled : .unreachable(String(describing: error.underlyingError))
    } catch {
        throw isCancellation(error) ? .cancelled : .unreachable(String(describing: error))
    }
}

/// A task cancelled while waiting: Swift's `CancellationError` or URLSession's own `.cancelled`.
private func isCancellation(_ error: any Error) -> Bool {
    if error is CancellationError { return true }
    if let error = error as? URLError, error.code == .cancelled { return true }
    return Task.isCancelled
}

/// Reads the JSON body of a documented answer (fails only if the content type is wrong).
private func body<Body>(_ read: () throws -> Body) throws(APIError) -> Body {
    do {
        return try read()
    } catch {
        throw .invalidResponse("unexpected content type")
    }
}

/// The server's error answers look like `{"error": "bank_rate_limited", "detail": "..."}`.
private func serverError(_ status: Int, _ payload: UndocumentedPayload) async -> APIError {
    struct ErrorBody: Decodable { let error: String }
    guard let body = payload.body,
        let data = try? await Data(collecting: body, upTo: 64 * 1024),
        let decoded = try? JSONDecoder().decode(ErrorBody.self, from: data)
    else {
        return .server(status: status, code: nil)
    }
    return .server(status: status, code: decoded.error)
}

/// Accepts timestamps with and without fractional seconds: the server sends
/// "2026-11-21T12:00:00Z" as well as "2026-11-21T12:00:00.143000+01:00".
struct FlexibleISO8601DateTranscoder: DateTranscoder {
    func encode(_ date: Date) throws -> String {
        date.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true))
    }

    func decode(_ string: String) throws -> Date {
        for style in [
            Date.ISO8601FormatStyle(includingFractionalSeconds: true),
            Date.ISO8601FormatStyle(),
        ] {
            if let date = try? style.parse(string) { return date }
        }
        throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "bad timestamp"))
    }
}
