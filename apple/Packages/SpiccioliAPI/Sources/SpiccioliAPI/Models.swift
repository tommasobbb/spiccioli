import Foundation
import SpiccioliCore

// What the app receives from the server, with typed values instead of API strings:
// amounts are Money, days are CalendarDay, ids are UUID. The raw generated types stay internal.
// Enum raw values are the API strings.

/// Who a device token belongs to.
public struct Me: Hashable, Sendable {
    public let userID: UUID
    /// The name given to the token (`make token DEVICE=iPhone`).
    public let device: String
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

/// What an imported file changed, in movements. `skipped` counts the rows that were not read.
public struct ImportSummary: Hashable, Sendable {
    public let new: Int
    public let updated: Int
    public let removed: Int
    public let skipped: Int

    public init(new: Int, updated: Int, removed: Int, skipped: Int) {
        self.new = new
        self.updated = updated
        self.removed = removed
        self.skipped = skipped
    }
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
    /// Set on accounts the server creates on its own (cash, Satispay): translate it when `name` is nil.
    public let key: String?
    public let name: String?
    public let type: AccountType
    public let currency: String
    public let balances: [Balance]
}

/// A balance the bank reported at a moment (rilevazione del saldo).
public struct Balance: Hashable, Sendable {
    public let amount: Money
    public let type: BalanceType
    public let observedAt: Date
}
