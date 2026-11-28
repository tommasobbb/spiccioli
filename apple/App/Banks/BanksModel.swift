import Foundation
import Observation
import SpiccioliAPI
import SpiccioliCore

/// State of the banks screen: connections with their accounts, connecting a new bank.
@Observable @MainActor
final class BanksModel {
    private(set) var connections: [BankConnection] = []
    private(set) var accounts: [RemoteAccount] = []
    /// The banks that can be connected, by name ("Banca Sella" before "BPER").
    private(set) var institutions: [BankInstitution] = []
    var message: String?
    private let client: SpiccioliClient

    init(client: SpiccioliClient) {
        self.client = client
    }

    /// Connections whose permission is running out or ran out. A pending one has no consent yet.
    var toRenew: [BankConnection] {
        connections.filter {
            $0.status != .pending && ($0.consent == .expiringSoon || $0.consent == .expired)
        }
    }

    /// The bank behind an account ("Fineco"), once the connections are loaded.
    func institution(of connectionID: UUID?) -> String? {
        connections.first { $0.id == connectionID }?.institution
    }

    /// The banks whose name contains what is typed; all of them while nothing is.
    func institutions(matching query: String) -> [BankInstitution] {
        institutions.filter { TextSearch.matches($0.name, query: query) }
    }

    func accounts(of connection: BankConnection) -> [RemoteAccount] {
        accounts.filter { $0.connectionID == connection.id }
    }

    /// Called by more than one screen at once (Tu and Banche), and cut short when one goes away:
    /// a cancelled load is not an error, and a load that works clears the last one's message.
    func load() async {
        do {
            connections = try await client.connections().filter { $0.status != .disconnected }
            accounts = try await client.accounts()
            message = nil
        } catch APIError.cancelled {
            return
        } catch {
            message = error.message
        }
    }

    func loadInstitutions() async {
        do {
            institutions = try await client.institutions().sorted {
                $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
        } catch APIError.cancelled {
            return
        } catch {
            message = error.message
        }
    }

    /// The consent page to open in the browser; the list reloads when the app is active again.
    func authorizationURL(for institution: BankInstitution) async -> URL? {
        do {
            return try await client.connect(
                institution: institution.name, country: institution.country
            ).url
        } catch {
            message = error.message
            return nil
        }
    }

    func renewalURL(for connection: BankConnection) async -> URL? {
        do {
            return try await client.reauthorize(connectionID: connection.id).url
        } catch {
            message = error.message
            return nil
        }
    }

    func sync(_ connection: BankConnection) async {
        do {
            let result = try await client.sync(connectionID: connection.id)
            message =
                result.note(for: connection.institution)
                ?? "\(connection.institution): \(result.newMovements) nuovi, \(result.updatedMovements) aggiornati."
        } catch {
            message = error.message
        }
        await load()
    }

    func disconnect(_ connection: BankConnection) async {
        do {
            try await client.disconnect(connectionID: connection.id)
        } catch {
            message = error.message
        }
        await load()
    }
}
