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

extension APIError {
    /// Whether the same request may work later (server unreachable or failing). A refusal of the
    /// request itself (4xx: e.g. a file that is not a Satispay export) never will.
    public var isWorthRetrying: Bool {
        switch self {
        case .unreachable: true
        case .server(let status, _): status >= 500 || status == 429
        case .invalidResponse: false
        }
    }
}
