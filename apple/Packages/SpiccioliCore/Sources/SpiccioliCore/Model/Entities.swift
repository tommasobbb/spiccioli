import Foundation

// The data model's entities (Modello dati), as plain values: no database, no networking.
// They are what the server sends, what the device stores and what the app shows.

/// The permission given to a bank (collegamento). Only its public fields reach the device.
public struct Connection: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let institution: String
    public let country: String
    public let status: ConnectionStatus
    public let expiresAt: Date?
    public let lastSyncedAt: Date?

    public init(
        id: UUID, institution: String, country: String, status: ConnectionStatus,
        expiresAt: Date?, lastSyncedAt: Date?
    ) {
        self.id = id
        self.institution = institution
        self.country = country
        self.status = status
        self.expiresAt = expiresAt
        self.lastSyncedAt = lastSyncedAt
    }
}

/// A place where money is (conto). Accounts the server creates on its own (cash) have a fixed
/// `key` and no `name` until renamed: the app translates the key.
public struct Account: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let connectionID: UUID?
    public let key: String?
    public var name: String?
    /// Fixed once the account exists.
    public let type: AccountType
    public let feed: Feed
    public let currency: String
    public var archivedAt: Date?
    /// False only for cash I don't follow: what I withdraw counts as spent when I withdraw it.
    public var isTracked: Bool

    public var isArchived: Bool { archivedAt != nil }
    /// The user types its movements (cash, meal vouchers...).
    public var isManual: Bool { feed == .manual }
    /// Cash whose withdrawals the summary counts as spending (`Summary`).
    public var isUntrackedCash: Bool { type == .cash && !isTracked }
    /// Restricted money: the summary counts it, but says how much it is (`Summary`).
    public var isMealVouchers: Bool { type == .mealVouchers }
    /// A wallet a bank connection feeds (PayPal): it never reports a top-up from a card.
    public var isFedWallet: Bool { type == .wallet && feed == .bank }
    /// Where the Core generates the other half of a transfer (`Transfers`): no source tells it.
    public var takesGeneratedHalves: Bool { isManual || isFedWallet }

    public init(
        id: UUID, connectionID: UUID?, key: String? = nil, name: String?, type: AccountType,
        feed: Feed, currency: String, archivedAt: Date? = nil, isTracked: Bool = true
    ) {
        self.id = id
        self.connectionID = connectionID
        self.key = key
        self.name = name
        self.type = type
        self.feed = feed
        self.currency = currency
        self.archivedAt = archivedAt
        self.isTracked = isTracked
    }
}

/// A balance known at a moment (rilevazione del saldo).
public struct BalanceSnapshot: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let accountID: UUID
    public let amount: Money
    public let type: BalanceType
    public let observedAt: Date

    public init(id: UUID, accountID: UUID, amount: Money, type: BalanceType, observedAt: Date) {
        self.id = id
        self.accountID = accountID
        self.amount = amount
        self.type = type
        self.observedAt = observedAt
    }
}

/// The fact on the account (movimento). Facts come from the source; on a movement from the
/// source the user writes only `title` and `review`.
public struct Movement: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let accountID: UUID
    public let sourceRecordID: UUID?
    /// When I paid.
    public let date: CalendarDay
    /// When the bank booked it; nil while pending.
    public let bookingDate: CalendarDay?
    /// Signed, in the account currency: negative = money leaving the account.
    public let amount: Money
    /// On the receipt, when it was in another currency. Only to show.
    public let originalAmount: Money?
    /// In the user's base currency, fixed when the movement was born. For statistics.
    public let baseAmount: Money
    public let counterparty: String?
    public let description: String
    public var title: String?
    public let status: MovementStatus
    public let origin: Origin
    public var review: Review
    /// Set when this movement turned out to be the same payment as another (rule 6).
    public var mergedInto: UUID?
    /// The other half of a transfer: the two halves point to each other.
    public var transferWith: UUID?
    public let createdAt: Date
    /// Set on a survivor (rule 6): what was merged into it, to separate them again.
    public var merge: MergedPart?

    public init(
        id: UUID, accountID: UUID, sourceRecordID: UUID?, date: CalendarDay,
        bookingDate: CalendarDay?, amount: Money, originalAmount: Money?, baseAmount: Money,
        counterparty: String?, description: String, title: String?, status: MovementStatus,
        origin: Origin, review: Review, mergedInto: UUID?, transferWith: UUID?, createdAt: Date,
        merge: MergedPart? = nil
    ) {
        self.id = id
        self.accountID = accountID
        self.sourceRecordID = sourceRecordID
        self.date = date
        self.bookingDate = bookingDate
        self.amount = amount
        self.originalAmount = originalAmount
        self.baseAmount = baseAmount
        self.counterparty = counterparty
        self.description = description
        self.title = title
        self.status = status
        self.origin = origin
        self.review = review
        self.mergedInto = mergedInto
        self.transferWith = transferWith
        self.createdAt = createdAt
        self.merge = merge
    }
}

/// What a survivor is merged with, told by the server: the movement that went away, and the
/// facts I had typed (the merged movement's, or the ones the survivor had before the bank's
/// replaced them). The device needs both to separate them again (`Unmerge`).
public struct MergedPart: Hashable, Sendable {
    public let mergedID: UUID
    public let date: CalendarDay
    public let amount: Money
    public let counterparty: String?
    public let description: String

    public init(
        mergedID: UUID, date: CalendarDay, amount: Money, counterparty: String?,
        description: String
    ) {
        self.mergedID = mergedID
        self.date = date
        self.amount = amount
        self.counterparty = counterparty
        self.description = description
    }
}

/// What a piece of a movement means to me (ripartizione). The splits of a movement always add
/// up to its amount, in its currency (rule 1).
public struct Split: Identifiable, Hashable, Sendable {
    public let id: UUID
    public var amount: Money
    /// Nil: not classified yet.
    public var kind: SplitKind?
    public var classifiedBy: ClassifiedBy
    /// It must fit the kind: see `SplitKind.categoryKind`.
    public var categoryID: UUID?
    /// Only for a transfer: the other account. Toward a manual account the Core generates the
    /// other half (`Transfers`). Nil on a transfer: "a transfer, where to I'll say later".
    public var transferAccountID: UUID?
    /// Only on a transfer to a manual account in another currency: what arrived there, in that
    /// account's currency (fixed, so not repeated here), with the opposite sign (−92,30 € out,
    /// 100 in the dollar cash). The generated half takes it; until it is said, none is generated.
    public var transferAmount: Decimal?
    /// Only on an expense I paid for others too (anticipo).
    public var advance: Advance?
    /// Only on a refund: the expenses it pays back (abbinamenti), each with its amount.
    public var allocations: [RefundAllocation]
    /// Only on a refund: who sent it. Their debtors' shares count what it pays back.
    public var personID: UUID?
    /// Only on an expense or a refund: the event (a trip, a project) it belongs to.
    public var eventID: UUID?
    /// Only on an expense, an income or a refund: the months it counts in (competenza), when
    /// not only the month of its payment.
    public var accrual: Accrual?

    public init(
        id: UUID, amount: Money, kind: SplitKind?, classifiedBy: ClassifiedBy,
        categoryID: UUID? = nil, transferAccountID: UUID? = nil, advance: Advance? = nil,
        allocations: [RefundAllocation] = [], personID: UUID? = nil, eventID: UUID? = nil,
        transferAmount: Decimal? = nil, accrual: Accrual? = nil
    ) {
        self.id = id
        self.amount = amount
        self.kind = kind
        self.classifiedBy = classifiedBy
        self.categoryID = categoryID
        self.transferAccountID = transferAccountID
        self.advance = advance
        self.allocations = allocations
        self.personID = personID
        self.eventID = eventID
        self.transferAmount = transferAmount
        self.accrual = accrual
    }

    /// The same meaning under another id: my split moving to another movement (a merge).
    public func withID(_ id: UUID) -> Split {
        Split(
            id: id, amount: amount, kind: kind, classifiedBy: classifiedBy, categoryID: categoryID,
            transferAccountID: transferAccountID, advance: advance, allocations: allocations,
            personID: personID, eventID: eventID, transferAmount: transferAmount,
            accrual: accrual)
    }
}

/// The months a split counts in, when not only the month of its payment (competenza): the
/// yearly car tax paid on 15 March counts on twelve months, March to February. The period may
/// start before or after the payment. Statistics spread it (`Summary`); balances, the list of
/// movements, a week and an event take the whole split on its payment day (data model, case 6).
public struct Accrual: Hashable, Sendable {
    /// One month is no accrual: the split counts in the month of its payment.
    public static let allowedMonths = 2...24

    public var start: CalendarMonth
    /// How many months, `start` included: see `allowedMonths`.
    public var months: Int

    public init(start: CalendarMonth, months: Int) {
        self.start = start
        self.months = months
    }

    /// The last month it counts in.
    public var end: CalendarMonth { start.adding(months: months - 1) }

    /// Which of its months `month` is, from 0 ("the third of 12" is 2). Nil outside them.
    public func index(of month: CalendarMonth) -> Int? {
        let index = month.months(since: start)
        return (0..<months).contains(index) ? index : nil
    }

    /// The part of `amount` that counts in `month`: an equal part to the cent, the cents left
    /// over on the first months, so the parts add up to `amount` rounded to the cent (145,37 €
    /// on 12 months: 12,12 € in the first 5, 12,11 € in the other 7). Nil outside its months.
    public func part(of amount: Decimal, in month: CalendarMonth) -> Decimal? {
        guard let index = index(of: month) else { return nil }
        var hundredfold = amount * 100
        var rounded = Decimal()
        NSDecimalRound(&rounded, &hundredfold, 0, .plain)
        let cents = NSDecimalNumber(decimal: rounded).intValue
        let (each, left) = abs(cents).quotientAndRemainder(dividingBy: months)
        let part = each + (index < left ? 1 : 0)
        return Decimal(cents < 0 ? -part : part) / 100
    }
}

/// An expense I paid for others too (anticipo): what I said about it, never the amount I
/// expect back, so a tip or the bank settling another amount keeps it right. What it means (the
/// expected amount, my share, settled or not) is computed in `Advances`.
public struct Advance: Hashable, Sendable {
    public enum Mode: Hashable, Sendable {
        /// "Divided by N", me included: I expect back (N − 1)/N of the amount.
        case equalSplit(parts: Int)
        /// "My part is X" (positive, in the base currency): I expect back the rest.
        case myPart(Money)
        /// "I don't know yet": every refund matched to it lowers my share, the month is
        /// provisional until I close it.
        case unknown
    }

    public var mode: Mode
    /// Set only when I closed it by hand ("the rest is mine"): settled is computed otherwise.
    public var closedOn: CalendarDay?
    /// Who owes me, in the order I listed them. Optional: nobody listed is fine.
    public var debtors: [Debtor]

    public init(mode: Mode, closedOn: CalendarDay? = nil, debtors: [Debtor] = []) {
        self.mode = mode
        self.closedOn = closedOn
        self.debtors = debtors
    }
}

/// Someone who owes me part of an advance. `share` (positive or zero, in the base currency) is
/// set only when I wrote it; otherwise it is an equal share, computed in `Advances`, that follows
/// the amount.
public struct Debtor: Hashable, Sendable {
    public let personID: UUID
    public var share: Money?

    public init(personID: UUID, share: Money? = nil) {
        self.personID = personID
        self.share = share
    }
}

/// Someone who owes me money or sends it back (persona): a free name, no address book. Two people
/// may share a name.
public struct Person: Identifiable, Hashable, Sendable {
    public let id: UUID
    public var name: String

    public init(id: UUID, name: String) {
        self.id = id
        self.name = name
    }
}

/// My settings that every device follows (preferenze): one row, made by the server the first
/// time a device sets one. Each field changes on its own (`Mutation.setTrackingStart`,
/// `Mutation.setHomeCards`).
public struct Preferences: Hashable, Sendable {
    public let id: UUID
    /// The first payment day the app shows ("Traccio da…"); nil = every movement.
    public var trackingStart: CalendarDay?
    /// The cards of the Home in order, as they travel; nil = the app's own choice.
    public var homeCards: [String]?

    public init(id: UUID, trackingStart: CalendarDay? = nil, homeCards: [String]? = nil) {
        self.id = id
        self.trackingStart = trackingStart
        self.homeCards = homeCards
    }

    public var trackingWindow: TrackingWindow { TrackingWindow(start: trackingStart) }
}

/// A trip or a project (Amsterdam, the new kitchen) that expenses and refunds belong to. Its
/// total counts my share (`Events`). The dates are optional and only shown: the total counts
/// every split in the event, whatever its day. Archived, splits keep it; deleted, they lose it.
public struct Event: Identifiable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var startDate: CalendarDay?
    public var endDate: CalendarDay?
    public var archivedAt: Date?

    public var isArchived: Bool { archivedAt != nil }

    public init(
        id: UUID, name: String, startDate: CalendarDay? = nil, endDate: CalendarDay? = nil,
        archivedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.startDate = startDate
        self.endDate = endDate
        self.archivedAt = archivedAt
    }
}

/// How much of a refund pays back one expense split (abbinamento del rimborso). The amount is
/// positive, in the base currency. Proposed when I match, then fixed: changing what another
/// expense expects does not move it.
public struct RefundAllocation: Hashable, Sendable {
    public let expenseSplitID: UUID
    public var amount: Money

    public init(expenseSplitID: UUID, amount: Money) {
        self.expenseSplitID = expenseSplitID
        self.amount = amount
    }
}

/// A category of expenses or of income (categoria), at most two levels deep.
/// Default ones have a fixed `key` and no `name` until renamed: the app translates the key.
/// Categories are archived, never deleted: splits keep pointing to them.
public struct Category: Identifiable, Hashable, Sendable {
    public let id: UUID
    public var parentID: UUID?
    /// Fixed once the category exists.
    public let kind: CategoryKind
    public let key: String?
    public var name: String?
    /// Order among siblings.
    public var position: Int
    public var archivedAt: Date?
    /// The look the user chose: an SF Symbol name and a pastel's name. Nil = the app's default
    /// (`CategoryTree.lookChoices`); a value the app does not know falls back to it too.
    public var symbol: String?
    public var color: String?

    public var isArchived: Bool { archivedAt != nil }

    public init(
        id: UUID, parentID: UUID?, kind: CategoryKind, key: String?, name: String?,
        position: Int, archivedAt: Date?, symbol: String? = nil, color: String? = nil
    ) {
        self.id = id
        self.parentID = parentID
        self.kind = kind
        self.key = key
        self.name = name
        self.position = position
        self.archivedAt = archivedAt
        self.symbol = symbol
        self.color = color
    }
}

/// "If a movement looks like this, it means that" (regola). Rules are data: they sync between
/// devices and run only on the device (`RuleEngine`). Conditions are optional, but at least one
/// is set: they must all hold for the rule to match.
public struct Rule: Identifiable, Hashable, Sendable {
    public let id: UUID
    /// Priority: the first matching rule wins (then the smaller id, so every device agrees).
    public var position: Int
    /// Found in the counterparty or the description, ignoring case and accents.
    public var text: String?
    public var accountID: UUID?
    public var direction: RuleDirection
    /// Bounds on the absolute base amount, both included. Not negative.
    public var amountMin: Decimal?
    public var amountMax: Decimal?
    /// What the movement's split becomes.
    public var kind: SplitKind
    public var categoryID: UUID?
    /// Only for a transfer rule: where the money goes ("PRELIEVO" → Cash).
    public var transferAccountID: UUID?
    /// A sure rule also marks a new movement as seen (it leaves the inbox).
    public var sure: Bool

    public init(
        id: UUID, position: Int, text: String?, accountID: UUID? = nil,
        direction: RuleDirection = .any, amountMin: Decimal? = nil, amountMax: Decimal? = nil,
        kind: SplitKind, categoryID: UUID? = nil, transferAccountID: UUID? = nil,
        sure: Bool = false
    ) {
        self.id = id
        self.position = position
        self.text = text
        self.accountID = accountID
        self.direction = direction
        self.amountMin = amountMin
        self.amountMax = amountMax
        self.kind = kind
        self.categoryID = categoryID
        self.transferAccountID = transferAccountID
        self.sure = sure
    }
}

/// A suggestion I said no to (suggerimento scartato, rule 7): its kind and the two things the
/// app wanted to link, smaller id first. Kept so the suggestion never comes back, on any device.
public struct DismissedSuggestion: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let kind: SuggestionKind
    public let a: UUID
    public let b: UUID

    public init(id: UUID, kind: SuggestionKind, a: UUID, b: UUID) {
        self.id = id
        self.kind = kind
        self.a = a
        self.b = b
    }
}
