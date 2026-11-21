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
        var parsedRules: [Synced<Rule>] = []
        for row in rules { parsedRules.append(try row.model()) }
        var parsedMovements: [Synced<MovementBlock>] = []
        for row in movements { parsedMovements.append(try row.model()) }
        return ChangePage(
            until: Int64(until), hasMore: hasMore, connections: parsedConnections,
            accounts: parsedAccounts, balances: parsedBalances, categories: parsedCategories,
            rules: parsedRules, movements: parsedMovements)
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
                name: name, type: try mirror(_type), feed: try mirror(feed), currency: currency),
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
                sure: sure),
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
            createdAt: createdAt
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
                    }))
        }
        return Synced(
            MovementBlock(
                movement: movement, splits: parsedSplits, splitsVersion: Int64(splitsVersion)),
            version: Int64(version), deletedAt: deletedAt)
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
                    splits: splits.map { split in
                        .init(
                            id: apiID(split.id), amount: split.amount.amount.description,
                            kind: split.kind.map(mirrorKnown),
                            classifiedBy: mirrorKnown(split.classifiedBy),
                            categoryId: split.categoryID.map(apiID))
                    }))
        case .upsertCategory(let id, let category):
            .upsertCategory(
                .init(
                    _type: .upsertCategory, id: apiID(id), categoryId: apiID(category.id),
                    parentId: category.parentID.map(apiID), kind: mirrorKnown(category.kind),
                    name: category.name, position: category.position,
                    archived: category.isArchived))
        case .upsertRule(let id, let rule):
            .upsertRule(
                .init(
                    _type: .upsertRule, id: apiID(id), ruleId: apiID(rule.id),
                    position: rule.position, text: rule.text, accountId: rule.accountID.map(apiID),
                    direction: mirrorKnown(rule.direction),
                    amountMin: rule.amountMin.map(apiDecimal),
                    amountMax: rule.amountMax.map(apiDecimal), kind: mirrorKnown(rule.kind),
                    categoryId: rule.categoryID.map(apiID), sure: rule.sure))
        case .deleteRule(let id, let ruleID):
            .deleteRule(.init(_type: .deleteRule, id: apiID(id), ruleId: apiID(ruleID)))
        }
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
