import Foundation
import SpiccioliCore

// Generated API types → public models. Every string from the server is validated here, once.

extension Components.Schemas.MovementOut {
    func model() throws(APIError) -> RemoteMovement {
        RemoteMovement(
            id: try parseID(id),
            accountID: try parseID(accountId),
            date: try parseDay(date),
            bookingDate: try bookingDate.map { (day) throws(APIError) in try parseDay(day) },
            amount: try parseMoney(amount, currency),
            counterparty: counterparty,
            description: description,
            title: title,
            status: try mirror(status),
            review: try mirror(review)
        )
    }
}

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

private func parseID(_ value: String) throws(APIError) -> UUID {
    guard let id = UUID(uuidString: value) else { throw .invalidResponse("bad id: \(value)") }
    return id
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
