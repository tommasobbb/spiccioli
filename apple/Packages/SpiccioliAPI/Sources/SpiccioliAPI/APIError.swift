import Foundation

/// Everything that can go wrong talking to the server.
public enum APIError: Error, Equatable, Sendable {
    /// No answer: server down, no network, wrong address.
    case unreachable(String)
    /// The caller stopped waiting (its screen went away, a refresh was dropped): not a failure,
    /// nothing to tell the user.
    case cancelled
    /// The server answered with an error. `code` is its slug, e.g. "bank_rate_limited".
    case server(status: Int, code: String?)
    /// The answer does not respect the contract (bad amount, date or id).
    case invalidResponse(String)
}

extension APIError {
    /// The server does not accept the device token (missing, wrong or revoked).
    public var isUnauthorized: Bool {
        if case .server(401, _) = self { true } else { false }
    }

    /// Whether the same request may work later (server unreachable or failing, or a token it no
    /// longer accepts: it works again after signing in). A refusal of the request itself (other
    /// 4xx: e.g. a file that is not a Satispay export) never will.
    public var isWorthRetrying: Bool {
        switch self {
        case .unreachable, .cancelled: true
        case .server(let status, _): status >= 500 || status == 429 || status == 401
        case .invalidResponse: false
        }
    }
}
