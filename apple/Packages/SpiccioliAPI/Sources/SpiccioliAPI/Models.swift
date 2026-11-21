import Foundation
import SpiccioliCore

// What the app receives from the server, with typed values instead of API strings:
// amounts are Money, days are CalendarDay, ids are UUID. The raw generated types stay internal.
// Enum raw values are the API strings.

/// A movement as the server sends it: the fact on the account, without its splits yet.
public struct RemoteMovement: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let accountID: UUID
    /// When I paid.
    public let date: CalendarDay
    /// When the bank booked it; nil while pending.
    public let bookingDate: CalendarDay?
    /// Signed, in the account currency: negative = money leaving the account.
    public let amount: Money
    public let counterparty: String?
    public let description: String
    /// The only field the user writes.
    public let title: String?
    public let status: MovementStatus
    public let review: Review
}

public struct MovementPage: Hashable, Sendable {
    public let items: [RemoteMovement]
    /// Pass it back to get the next (older) page; nil on the last page.
    public let nextCursor: String?
}

public enum MovementStatus: String, Sendable {
    case pending, booked
}

public enum Review: String, Sendable {
    case new, seen
    case needsReview = "needs_review"
}

/// The permission given to a bank (collegamento).
public struct BankConnection: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let institution: String
    public let country: String
    public let status: ConnectionStatus
    /// Nil until the bank has given consent.
    public let consent: ConsentStatus?
    public let expiresAt: Date?
    public let lastSyncedAt: Date?
}

public enum ConnectionStatus: String, Sendable {
    case pending, active, revoked, disconnected
}

public enum ConsentStatus: String, Sendable {
    case active, expired
    case expiringSoon = "expiring_soon"
}

public struct BankInstitution: Identifiable, Hashable, Sendable {
    public var id: String { "\(country)/\(name)" }
    public let name: String
    public let country: String
    public let logoURL: URL?
}

/// Open `url` in a browser: the bank asks for consent, then sends the browser back to the server.
public struct BankAuthorization: Hashable, Sendable {
    public let connectionID: UUID
    public let url: URL
}

public struct SyncResult: Hashable, Sendable {
    public let outcome: SyncOutcome
    /// Why it did not run, when `outcome` is `.blocked`.
    public let block: SyncBlock?
    public let newMovements: Int
    public let updatedMovements: Int
    public let removedMovements: Int
    public let error: String?
}

public enum SyncOutcome: String, Sendable {
    case success, blocked, failed
}

public enum SyncBlock: String, Sendable {
    case consentExpired = "consent_expired"
    case dailyLimitReached = "daily_limit_reached"
    case tooSoon = "too_soon"
}

public struct RemoteAccount: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let connectionID: UUID?
    public let name: String
    public let type: AccountType
    public let currency: String
    public let balances: [Balance]
}

public enum AccountType: String, Sendable {
    case current, card, savings, wallet, cash, satispay, deposit, investments, other
    case mealVouchers = "meal_vouchers"
}

/// A balance the bank reported at a moment (rilevazione del saldo).
public struct Balance: Hashable, Sendable {
    public let amount: Money
    public let type: BalanceType
    public let observedAt: Date
}

public enum BalanceType: String, Sendable {
    case booked, available
}
