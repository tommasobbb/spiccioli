import Foundation

/// Everything that can go wrong talking to the server.
public enum APIError: Error, Equatable, Sendable {
    /// No answer: server down, no network, wrong address.
    case unreachable(String)
    /// The server answered with an error. `code` is its slug, e.g. "bank_rate_limited".
    case server(status: Int, code: String?)
    /// The answer does not respect the contract (bad amount, date or id).
    case invalidResponse(String)
}
