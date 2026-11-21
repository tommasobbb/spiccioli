import SpiccioliAPI
import SpiccioliCore
import SpiccioliStore

/// The server as the store's sync sees it. The store knows nothing about HTTP and the client
/// nothing about the store: the app, which knows both, passes one to the other.
struct ServerChanges: ChangesRemote {
    let client: SpiccioliClient

    func changes(since: Int64, limit: Int) async throws -> ChangePage {
        try await client.changes(since: since, limit: limit)
    }

    func push(_ mutations: [Mutation]) async throws -> [MutationResult] {
        try await client.push(mutations)
    }
}
