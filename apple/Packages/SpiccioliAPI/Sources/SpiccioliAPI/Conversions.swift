import Foundation
import SpiccioliCore

// Foundation also brings the Objective-C runtime's `Category`: a name declared in this module
// wins over both imports.
typealias Category = SpiccioliCore.Category

// Generated API types → public models. Every string from the server is validated here, once.

extension Components.Schemas.ConnectionOut {
    func model() throws(APIError) -> BankConnection {
        BankConnection(
            id: try parseID(id),
            institution: institution,
            country: country,
            status: try mirror(status),
            consent: try consent.map { (value) throws(APIError) in try mirror(value) },
            expiresAt: expiresAt,
            lastSyncedAt: lastSyncedAt
        )
    }
}

extension Components.Schemas.MeOut {
    func model() throws(APIError) -> Me {
        Me(userID: try parseID(userId), device: device)
    }
}

extension Components.Schemas.AccountOut {
    func model() throws(APIError) -> RemoteAccount {
        var parsedBalances: [Balance] = []
        for balance in balances {
            parsedBalances.append(
                Balance(
                    amount: try parseMoney(balance.amount, balance.currency),
                    type: try mirror(balance.balanceType),
                    observedAt: balance.observedAt
                ))
        }
        return RemoteAccount(
            id: try parseID(id),
            connectionID: try connectionId.map { (value) throws(APIError) in try parseID(value) },
            key: key,
            name: name,
            type: try mirror(_type),
            currency: currency,
            balances: parsedBalances
        )
    }
}

extension Components.Schemas.AuthorizationOut {
    func model() throws(APIError) -> BankAuthorization {
        guard let url = URL(string: authorizationUrl) else {
            throw .invalidResponse("authorization_url is not a URL")
        }
        return BankAuthorization(connectionID: try parseID(connectionId), url: url)
    }
}

extension Components.Schemas.SyncRunOut {
    func model() throws(APIError) -> SyncResult {
        SyncResult(
            outcome: try mirror(outcome),
            block: try block.map { (value) throws(APIError) in try mirror(value) },
            newMovements: newMovements,
            updatedMovements: updatedMovements,
            removedMovements: removedMovements,
            error: error
        )
    }
}

extension Components.Schemas.ImportOut {
    func model() -> ImportSummary {
        ImportSummary(new: new, updated: updated, removed: removed, skipped: skipped)
    }
}

extension Components.Schemas.InstitutionOut {
    func model() -> BankInstitution {
        BankInstitution(name: name, country: country, logoURL: logoUrl.flatMap(URL.init(string:)))
    }
}

// MARK: Device sync (GET and POST /v1/changes) → the Core's sync payloads

extension Components.Schemas.ChangesOut {
    func model() throws(APIError) -> ChangePage {
        var parsedConnections: [Synced<Connection>] = []
        for row in connections { parsedConnections.append(try row.model()) }
        var parsedAccounts: [Synced<Account>] = []
        for row in accounts { parsedAccounts.append(try row.model()) }
        var parsedBalances: [Synced<BalanceSnapshot>] = []
        for row in balances { parsedBalances.append(try row.model()) }
        var parsedCategories: [Synced<Category>] = []
        for row in categories { parsedCategories.append(try row.model()) }
        var parsedPeople: [Synced<Person>] = []
        for row in people { parsedPeople.append(try row.model()) }
        var parsedEvents: [Synced<Event>] = []
        for row in events { parsedEvents.append(try row.model()) }
        var parsedRules: [Synced<Rule>] = []
        for row in rules { parsedRules.append(try row.model()) }
        var parsedDismissals: [Synced<DismissedSuggestion>] = []
        for row in dismissedSuggestions { parsedDismissals.append(try row.model()) }
        var parsedMovements: [Synced<MovementBlock>] = []
        for row in movements { parsedMovements.append(try row.model()) }
        return ChangePage(
            until: Int64(until), hasMore: hasMore, connections: parsedConnections,
            accounts: parsedAccounts, balances: parsedBalances, categories: parsedCategories,
            people: parsedPeople, events: parsedEvents, rules: parsedRules,
            dismissedSuggestions: parsedDismissals, preferences: try preferences?.model(),
            movements: parsedMovements)
    }
}

extension Components.Schemas.SyncedPreferences {
    func model() throws(APIError) -> Synced<Preferences> {
        Synced(
            Preferences(
                id: try parseID(id),
                trackingStart: try trackingStart.map { (day) throws(APIError) in
                    try parseDay(day)
                },
                homeCards: homeCards),
            version: Int64(version), deletedAt: nil)
    }
}

extension Components.Schemas.SyncedConnection {
    func model() throws(APIError) -> Synced<Connection> {
        Synced(
            Connection(
                id: try parseID(id), institution: institution, country: country,
                status: try mirror(status), expiresAt: expiresAt, lastSyncedAt: lastSyncedAt),
            version: Int64(version), deletedAt: deletedAt)
    }
}

extension Components.Schemas.SyncedAccount {
    func model() throws(APIError) -> Synced<Account> {
        Synced(
            Account(
                id: try parseID(id),
                connectionID: try connectionId.map { (value) throws(APIError) in try parseID(value)
                },
                key: key, name: name, type: try mirror(_type), feed: try mirror(feed),
                currency: currency, archivedAt: archivedAt, isTracked: tracked),
            version: Int64(version), deletedAt: deletedAt)
    }
}

extension Components.Schemas.SyncedBalance {
    func model() throws(APIError) -> Synced<BalanceSnapshot> {
        Synced(
            BalanceSnapshot(
                id: try parseID(id), accountID: try parseID(accountId),
                amount: try parseMoney(amount, currency), type: try mirror(balanceType),
                observedAt: observedAt),
            version: Int64(version), deletedAt: deletedAt)
    }
}

extension Components.Schemas.SyncedCategory {
    func model() throws(APIError) -> Synced<Category> {
        Synced(
            Category(
                id: try parseID(id),
                parentID: try parentId.map { (value) throws(APIError) in try parseID(value) },
                kind: try mirror(kind), key: key, name: name, position: position,
                archivedAt: archivedAt, symbol: symbol, color: color),
            version: Int64(version), deletedAt: deletedAt)
    }
}

extension Components.Schemas.SyncedPerson {
    func model() throws(APIError) -> Synced<Person> {
        Synced(
            Person(id: try parseID(id), name: name), version: Int64(version),
            deletedAt: deletedAt)
    }
}

extension Components.Schemas.SyncedEvent {
    func model() throws(APIError) -> Synced<Event> {
        Synced(
            Event(
                id: try parseID(id), name: name,
                startDate: try startDate.map { (day) throws(APIError) in try parseDay(day) },
                endDate: try endDate.map { (day) throws(APIError) in try parseDay(day) },
                archivedAt: archivedAt),
            version: Int64(version), deletedAt: deletedAt)
    }
}

extension Components.Schemas.SyncedRule {
    func model() throws(APIError) -> Synced<Rule> {
        Synced(
            Rule(
                id: try parseID(id), position: position, text: text,
                accountID: try accountId.map { (value) throws(APIError) in try parseID(value) },
                direction: try mirror(direction),
                amountMin: try amountMin.map { (value) throws(APIError) in try parseDecimal(value)
                },
                amountMax: try amountMax.map { (value) throws(APIError) in try parseDecimal(value)
                },
                kind: try mirror(kind),
                categoryID: try categoryId.map { (value) throws(APIError) in try parseID(value) },
                transferAccountID: try transferAccountId.map { (value) throws(APIError) in
                    try parseID(value)
                },
                sure: sure),
            version: Int64(version), deletedAt: deletedAt)
    }
}

extension Components.Schemas.SyncedDismissedSuggestion {
    func model() throws(APIError) -> Synced<DismissedSuggestion> {
        Synced(
            DismissedSuggestion(
                id: try parseID(id), kind: try mirror(kind), a: try parseID(a),
                b: try parseID(b)),
            version: Int64(version), deletedAt: deletedAt)
    }
}

extension Components.Schemas.SyncedMovement {
    func model() throws(APIError) -> Synced<MovementBlock> {
        var original: Money?
        if let originalAmount, let originalCurrency {
            original = try parseMoney(originalAmount, originalCurrency)
        }
        let movement = Movement(
            id: try parseID(id),
            accountID: try parseID(accountId),
            sourceRecordID: try sourceRecordId.map { (value) throws(APIError) in try parseID(value)
            },
            date: try parseDay(date),
            bookingDate: try bookingDate.map { (day) throws(APIError) in try parseDay(day) },
            amount: try parseMoney(amount, currency),
            originalAmount: original,
            baseAmount: try parseMoney(baseAmount, baseCurrency),
            counterparty: counterparty,
            description: description,
            title: title,
            status: try mirror(status),
            origin: try mirror(origin),
            review: try mirror(review),
            mergedInto: try mergedInto.map { (value) throws(APIError) in try parseID(value) },
            transferWith: try transferWith.map { (value) throws(APIError) in try parseID(value) },
            createdAt: createdAt,
            merge: try merge.map { (part) throws(APIError) in
                MergedPart(
                    mergedID: try parseID(part.mergedId), date: try parseDay(part.date),
                    amount: try parseMoney(part.amount, currency),
                    counterparty: part.counterparty, description: part.description)
            }
        )
        var parsedSplits: [Split] = []
        for split in splits {
            parsedSplits.append(
                Split(
                    id: try parseID(split.id), amount: try parseMoney(split.amount, split.currency),
                    kind: try split.kind.map { (value) throws(APIError) in try mirror(value) },
                    classifiedBy: try mirror(split.classifiedBy),
                    categoryID: try split.categoryId.map { (value) throws(APIError) in
                        try parseID(value)
                    },
                    transferAccountID: try split.transferAccountId.map {
                        (value) throws(APIError) in try parseID(value)
                    },
                    advance: try split.advance.map { (advance) throws(APIError) in
                        try advance.model(baseCurrency: baseCurrency)
                    },
                    allocations: try split.allocations.map { (allocation) throws(APIError) in
                        RefundAllocation(
                            expenseSplitID: try parseID(allocation.expenseSplitId),
                            amount: try parseMoney(allocation.amount, baseCurrency))
                    },
                    personID: try split.personId.map { (value) throws(APIError) in
                        try parseID(value)
                    },
                    eventID: try split.eventId.map { (value) throws(APIError) in
                        try parseID(value)
                    },
                    transferAmount: try split.transferAmount.map { (value) throws(APIError) in
                        try parseDecimal(value)
                    },
                    accrual: try split.accrual.map { (accrual) throws(APIError) in
                        Accrual(
                            start: CalendarMonth(containing: try parseDay(accrual.start)),
                            months: accrual.months)
                    }))
        }
        return Synced(
            MovementBlock(
                movement: movement, splits: parsedSplits, splitsVersion: Int64(splitsVersion)),
            version: Int64(version), deletedAt: deletedAt)
    }
}

extension Components.Schemas.SyncedAdvance {
    /// What I said about an expense I paid for others too. `my_part` is in the base currency.
    func model(baseCurrency: String) throws(APIError) -> Advance {
        let closed = try closedOn.map { (day) throws(APIError) in try parseDay(day) }
        let owing = try debtors.map { (debtor) throws(APIError) in
            Debtor(
                personID: try parseID(debtor.personId),
                share: try debtor.expectedShare.map { (value) throws(APIError) in
                    try parseMoney(value, baseCurrency)
                })
        }
        switch mode {
        case .equalSplit:
            guard let parts else { throw .invalidResponse("divided by how many?") }
            return Advance(mode: .equalSplit(parts: parts), closedOn: closed, debtors: owing)
        case .myPart:
            guard let myPart else { throw .invalidResponse("bad amount") }
            return Advance(
                mode: .myPart(try parseMoney(myPart, baseCurrency)), closedOn: closed,
                debtors: owing)
        case .unknown:
            return Advance(mode: .unknown, closedOn: closed, debtors: owing)
        }
    }
}

extension Components.Schemas.MutationResultOut {
    func model() throws(APIError) -> MutationResult {
        MutationResult(
            id: try parseID(id), outcome: try mirror(outcome), rejection: rejection?.rawValue,
            splitsVersion: splitsVersion.map(Int64.init))
    }
}

extension Mutation {
    /// The device's edit as the server expects it. Ids go lowercase, amounts as strings.
    var payload: Components.Schemas.PushIn.MutationsPayloadPayload {
        switch self {
        case .setTitle(let id, let movementID, let title):
            .setTitle(
                .init(_type: .setTitle, id: apiID(id), movementId: apiID(movementID), title: title))
        case .setReview(let id, let movementID, let review):
            .setReview(
                .init(
                    _type: .setReview, id: apiID(id), movementId: apiID(movementID),
                    review: mirrorKnown(review)))
        case .replaceSplits(let id, let movementID, let base, let splits):
            .replaceSplits(
                .init(
                    _type: .replaceSplits, id: apiID(id), movementId: apiID(movementID),
                    baseSplitsVersion: Int(base),
                    splits: splits.map(splitPayload)))
        case .upsertCategory(let id, let category):
            .upsertCategory(
                .init(
                    _type: .upsertCategory, id: apiID(id), categoryId: apiID(category.id),
                    parentId: category.parentID.map(apiID), kind: mirrorKnown(category.kind),
                    name: category.name, position: category.position,
                    archived: category.isArchived, symbol: category.symbol,
                    color: category.color))
        case .upsertPerson(let id, let person):
            .upsertPerson(
                .init(
                    _type: .upsertPerson, id: apiID(id), personId: apiID(person.id),
                    name: person.name))
        case .upsertEvent(let id, let event):
            .upsertEvent(
                .init(
                    _type: .upsertEvent, id: apiID(id), eventId: apiID(event.id),
                    name: event.name, startDate: event.startDate?.iso,
                    endDate: event.endDate?.iso, archived: event.isArchived))
        case .upsertRule(let id, let rule):
            .upsertRule(
                .init(
                    _type: .upsertRule, id: apiID(id), ruleId: apiID(rule.id),
                    position: rule.position, text: rule.text, accountId: rule.accountID.map(apiID),
                    direction: mirrorKnown(rule.direction),
                    amountMin: rule.amountMin.map(apiDecimal),
                    amountMax: rule.amountMax.map(apiDecimal), kind: mirrorKnown(rule.kind),
                    categoryId: rule.categoryID.map(apiID),
                    transferAccountId: rule.transferAccountID.map(apiID), sure: rule.sure))
        case .deleteEvent(let id, let eventID):
            .deleteEvent(.init(_type: .deleteEvent, id: apiID(id), eventId: apiID(eventID)))
        case .deleteRule(let id, let ruleID):
            .deleteRule(.init(_type: .deleteRule, id: apiID(id), ruleId: apiID(ruleID)))
        case .upsertAccount(let id, let account):
            .upsertAccount(
                .init(
                    _type: .upsertAccount, id: apiID(id), accountId: apiID(account.id),
                    name: account.name, accountType: mirrorKnown(account.type),
                    archived: account.isArchived, tracked: account.isTracked,
                    currency: account.currency))
        case .renameAccount(let id, let accountID, let name):
            .renameAccount(
                .init(
                    _type: .renameAccount, id: apiID(id), accountId: apiID(accountID), name: name))
        case .upsertManualMovement(let id, let block, let base):
            .upsertManualMovement(
                .init(
                    _type: .upsertManualMovement, id: apiID(id), movementId: apiID(block.id),
                    accountId: apiID(block.movement.accountID), date: block.movement.date.iso,
                    amount: apiDecimal(block.movement.amount.amount),
                    counterparty: block.movement.counterparty,
                    description: block.movement.description, baseSplitsVersion: Int(base),
                    splits: block.splits.map(splitPayload)))
        case .upsertGeneratedMovement(let id, let block, let base):
            .upsertGeneratedMovement(
                .init(
                    _type: .upsertGeneratedMovement, id: apiID(id), movementId: apiID(block.id),
                    // Always set on a generated half (`Transfers.half`); never its own id.
                    transferWith: apiID(block.movement.transferWith ?? block.id),
                    accountId: apiID(block.movement.accountID), date: block.movement.date.iso,
                    amount: apiDecimal(block.movement.amount.amount),
                    counterparty: block.movement.counterparty,
                    description: block.movement.description, baseSplitsVersion: Int(base),
                    splits: block.splits.map(splitPayload)))
        case .deleteMovement(let id, let movementID):
            .deleteMovement(
                .init(_type: .deleteMovement, id: apiID(id), movementId: apiID(movementID)))
        case .addBalanceSnapshot(let id, let snapshot):
            .addBalanceSnapshot(
                .init(
                    _type: .addBalanceSnapshot, id: apiID(id), snapshotId: apiID(snapshot.id),
                    accountId: apiID(snapshot.accountID),
                    amount: apiDecimal(snapshot.amount.amount), observedAt: snapshot.observedAt))
        case .mergeMovements(let id, let survivorID, let mergedID):
            .mergeMovements(
                .init(
                    _type: .mergeMovements, id: apiID(id), survivorId: apiID(survivorID),
                    mergedId: apiID(mergedID)))
        case .unmergeMovements(let id, let survivor, let merged, let base):
            .unmergeMovements(
                .init(
                    _type: .unmergeMovements, id: apiID(id), survivorId: apiID(survivor.id),
                    mergedId: apiID(merged.id), baseSplitsVersion: Int(base),
                    survivorSplits: survivor.splits.map(splitPayload),
                    mergedSplits: merged.splits.map(splitPayload)))
        case .dismissSuggestion(let id, let no):
            .dismissSuggestion(
                .init(
                    _type: .dismissSuggestion, id: apiID(id), suggestionId: apiID(no.id),
                    kind: mirrorKnown(no.kind), a: apiID(no.a), b: apiID(no.b)))
        case .linkTransfer(let id, let a, let b):
            .linkTransfer(.init(_type: .linkTransfer, id: apiID(id), a: apiID(a), b: apiID(b)))
        case .unlinkTransfer(let id, let a, let b):
            .unlinkTransfer(
                .init(_type: .unlinkTransfer, id: apiID(id), a: apiID(a), b: apiID(b)))
        case .setTrackingStart(let id, let day):
            .setTrackingStart(
                .init(_type: .setTrackingStart, id: apiID(id), trackingStart: day?.iso))
        case .setHomeCards(let id, let cards):
            .setHomeCards(.init(_type: .setHomeCards, id: apiID(id), homeCards: cards))
        }
    }
}

private func splitPayload(_ split: Split) -> Components.Schemas.SplitIn {
    .init(
        id: apiID(split.id), amount: apiDecimal(split.amount.amount),
        kind: split.kind.map(mirrorKnown), classifiedBy: mirrorKnown(split.classifiedBy),
        categoryId: split.categoryID.map(apiID),
        transferAccountId: split.transferAccountID.map(apiID),
        transferAmount: split.transferAmount.map(apiDecimal),
        advance: split.advance.map(advancePayload),
        allocations: split.allocations.isEmpty
            ? nil
            : split.allocations.map {
                .init(
                    expenseSplitId: apiID($0.expenseSplitID), amount: apiDecimal($0.amount.amount))
            },
        personId: split.personID.map(apiID), eventId: split.eventID.map(apiID),
        accrual: split.accrual.map { .init(start: $0.start.firstDay.iso, months: $0.months) })
}

private func advancePayload(_ advance: Advance) -> Components.Schemas.AdvanceIn {
    let closedOn = advance.closedOn?.iso
    let debtors: [Components.Schemas.DebtorIn]? =
        advance.debtors.isEmpty
        ? nil
        : advance.debtors.map {
            .init(
                personId: apiID($0.personID), expectedShare: $0.share.map { apiDecimal($0.amount) })
        }
    switch advance.mode {
    case .equalSplit(let parts):
        return .init(mode: .equalSplit, parts: parts, closedOn: closedOn, debtors: debtors)
    case .myPart(let part):
        return .init(
            mode: .myPart, myPart: apiDecimal(part.amount), closedOn: closedOn, debtors: debtors)
    case .unknown:
        return .init(mode: .unknown, closedOn: closedOn, debtors: debtors)
    }
}

private func apiID(_ id: UUID) -> String { id.uuidString.lowercased() }

private func parseID(_ value: String) throws(APIError) -> UUID {
    guard let id = UUID(uuidString: value) else { throw .invalidResponse("bad id: \(value)") }
    return id
}

/// Decimals travel as plain strings with a dot, whatever the device's locale.
private let apiLocale = Locale(identifier: "en_US_POSIX")

private func apiDecimal(_ value: Decimal) -> String {
    NSDecimalNumber(decimal: value).description(withLocale: apiLocale)
}

private func parseDecimal(_ value: String) throws(APIError) -> Decimal {
    guard let decimal = Decimal(string: value, locale: apiLocale) else {
        throw .invalidResponse("bad amount")  // never log amounts
    }
    return decimal
}

private func parseDay(_ value: String) throws(APIError) -> CalendarDay {
    do {
        return try CalendarDay(iso: value)
    } catch {
        throw .invalidResponse("bad day: \(value)")
    }
}

private func parseMoney(_ amount: String, _ currency: String) throws(APIError) -> Money {
    do {
        return try Money(parsing: amount, currency: currency)
    } catch {
        throw .invalidResponse("bad amount")  // never log amounts
    }
}

/// Generated enum → public enum with the same raw value (the API string).
private func mirror<Generated: RawRepresentable<String>, Public: RawRepresentable<String>>(
    _ value: Generated
) throws(APIError) -> Public {
    guard let mirrored = Public(rawValue: value.rawValue) else {
        throw .invalidResponse("unknown value: \(value.rawValue)")
    }
    return mirrored
}

/// Public enum → generated enum. Both mirror the same API strings, so this never fails unless
/// the two drift apart, which `make openapi` plus the tests would catch.
private func mirrorKnown<Public: RawRepresentable<String>, Generated: RawRepresentable<String>>(
    _ value: Public
) -> Generated {
    guard let mirrored = Generated(rawValue: value.rawValue) else {
        preconditionFailure("the API does not know \(value.rawValue)")
    }
    return mirrored
}
