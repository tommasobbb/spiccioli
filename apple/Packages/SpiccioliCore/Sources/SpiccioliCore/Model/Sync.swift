import Foundation

// What travels between the device and the server (GET and POST /v1/changes).
// Versions are the server's per-user change counter, never a clock (decision log).

/// A row as the server last wrote it: its version, and when it was deleted, if it was.
public struct Synced<Value: Hashable & Sendable>: Hashable, Sendable {
    public let value: Value
    public let version: Int64
    /// Not nil: the device removes the row.
    public let deletedAt: Date?

    public init(_ value: Value, version: Int64, deletedAt: Date?) {
        self.value = value
        self.version = version
        self.deletedAt = deletedAt
    }
}

/// A movement with all its splits: they always travel together, as one block.
public struct MovementBlock: Hashable, Sendable, Identifiable {
    public var movement: Movement
    public var splits: [Split]
    /// The block's version on the server: send it back when replacing the splits, so an edit
    /// made on top of an older block is refused as a conflict.
    public var splitsVersion: Int64

    public var id: UUID { movement.id }

    public init(movement: Movement, splits: [Split], splitsVersion: Int64) {
        self.movement = movement
        self.splits = splits
        self.splitsVersion = splitsVersion
    }
}

/// One page of `GET /v1/changes?since=`.
public struct ChangePage: Hashable, Sendable {
    /// Ask for `since: until` next time.
    public let until: Int64
    public let hasMore: Bool
    public let connections: [Synced<Connection>]
    public let accounts: [Synced<Account>]
    public let balances: [Synced<BalanceSnapshot>]
    public let categories: [Synced<Category>]
    public let rules: [Synced<Rule>]
    public let movements: [Synced<MovementBlock>]

    public init(
        until: Int64, hasMore: Bool, connections: [Synced<Connection>] = [],
        accounts: [Synced<Account>] = [], balances: [Synced<BalanceSnapshot>] = [],
        categories: [Synced<Category>] = [], rules: [Synced<Rule>] = [],
        movements: [Synced<MovementBlock>] = []
    ) {
        self.until = until
        self.hasMore = hasMore
        self.connections = connections
        self.accounts = accounts
        self.balances = balances
        self.categories = categories
        self.rules = rules
        self.movements = movements
    }
}

/// An edit made on the device. Each one sets a value, so sending it twice does no harm.
public enum Mutation: Hashable, Sendable {
    case setTitle(id: UUID, movementID: UUID, title: String?)
    case setReview(id: UUID, movementID: UUID, review: Review)
    /// The whole block: splits left out are removed.
    case replaceSplits(id: UUID, movementID: UUID, baseSplitsVersion: Int64, splits: [Split])
    /// The whole category, new or changed. Last writer wins. The server keeps `key` and sets
    /// its own archive time: only whether it is archived counts.
    case upsertCategory(id: UUID, category: Category)
    /// The whole rule, new or changed. Last writer wins.
    case upsertRule(id: UUID, rule: Rule)
    case deleteRule(id: UUID, ruleID: UUID)
    /// A manual account, new or changed. Last writer wins; the type is fixed.
    case upsertAccount(id: UUID, account: Account)
    /// A movement I typed with its whole split block, new (`baseSplitsVersion` 0) or changed.
    case upsertManualMovement(id: UUID, block: MovementBlock, baseSplitsVersion: Int64)
    /// Only a movement I typed and not reconciled yet.
    case deleteMovement(id: UUID, movementID: UUID)
    /// A balance counted on a manual account.
    case addBalanceSnapshot(id: UUID, snapshot: BalanceSnapshot)
    /// The same payment in two movements: the server moves the facts (rule 6).
    case mergeMovements(id: UUID, survivorID: UUID, mergedID: UUID)

    /// What a mutation changes. Edits of the same kind on the same target replace each other.
    public enum Target: Hashable, Sendable {
        case movement(UUID)
        case category(UUID)
        case rule(UUID)
        case account(UUID)
        case balance(UUID)
    }

    public var id: UUID {
        switch self {
        case .setTitle(let id, _, _), .setReview(let id, _, _), .replaceSplits(let id, _, _, _),
            .upsertCategory(let id, _), .upsertRule(let id, _), .deleteRule(let id, _),
            .upsertAccount(let id, _), .upsertManualMovement(let id, _, _),
            .deleteMovement(let id, _), .addBalanceSnapshot(let id, _),
            .mergeMovements(let id, _, _):
            id
        }
    }

    public var target: Target {
        switch self {
        case .setTitle(_, let movementID, _), .setReview(_, let movementID, _),
            .replaceSplits(_, let movementID, _, _), .deleteMovement(_, let movementID),
            .mergeMovements(_, _, let movementID):
            .movement(movementID)
        case .upsertManualMovement(_, let block, _):
            .movement(block.id)
        case .upsertAccount(_, let account):
            .account(account.id)
        case .addBalanceSnapshot(_, let snapshot):
            .balance(snapshot.id)
        case .upsertCategory(_, let category):
            .category(category.id)
        case .upsertRule(_, let rule):
            .rule(rule.id)
        case .deleteRule(_, let ruleID):
            .rule(ruleID)
        }
    }

    /// The movement it changes (the merged one, for a merge); nil for anything else.
    public var movementID: UUID? {
        if case .movement(let id) = target { id } else { nil }
    }
}

/// What the server did with a mutation.
public struct MutationResult: Hashable, Sendable {
    public enum Outcome: String, Sendable {
        case applied
        /// Another device changed it first: drop the edit, the next pull brings the winner.
        case conflict
        /// It can never apply (e.g. the movement is gone): drop it.
        case rejected
    }

    public let id: UUID
    public let outcome: Outcome
    /// Why it was rejected, as the server says it ("not_found", ...).
    public let rejection: String?
    /// After an applied `.replaceSplits`: the block's new version.
    public let splitsVersion: Int64?

    public init(id: UUID, outcome: Outcome, rejection: String? = nil, splitsVersion: Int64? = nil) {
        self.id = id
        self.outcome = outcome
        self.rejection = rejection
        self.splitsVersion = splitsVersion
    }
}
