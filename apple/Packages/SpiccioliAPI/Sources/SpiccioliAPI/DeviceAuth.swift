import Foundation
import HTTPTypes
import OpenAPIRuntime

/// How the client signs its requests: the device token (`make token`), read before every
/// request, and what to do when the server no longer accepts it.
public struct DeviceAuth: Sendable {
    /// The token to send now; nil sends the request without one.
    public var token: @Sendable () -> String?
    /// Called with the token the server refused (401), so a token pasted in the meantime is not
    /// thrown away by an answer to an older request.
    public var onRejected: @Sendable (String) async -> Void

    public init(
        token: @escaping @Sendable () -> String?,
        onRejected: @escaping @Sendable (String) async -> Void = { _ in }
    ) {
        self.token = token
        self.onRejected = onRejected
    }

    /// Always the same token, nothing done on a refusal: to check a token before keeping it.
    public static func fixed(_ token: String) -> DeviceAuth {
        DeviceAuth(token: { token })
    }
}

/// Adds `Authorization: Bearer <token>` to every request and reports a 401.
struct DeviceAuthMiddleware: ClientMiddleware {
    let auth: DeviceAuth

    func intercept(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String,
        next: @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        var request = request
        let token = auth.token()
        if let token {
            request.headerFields[.authorization] = "Bearer \(token)"
        }
        let (response, responseBody) = try await next(request, body, baseURL)
        if response.status == .unauthorized, let token {
            await auth.onRejected(token)
        }
        return (response, responseBody)
    }
}
