import SpiccioliAPI
import SpiccioliStore
import SwiftUI

@main
struct SpiccioliApp: App {
    private let client: SpiccioliClient
    private let store: LocalStore
    private let engine: SyncEngine
    private let storeProblem: String?

    init() {
        client = SpiccioliClient(serverURL: ServerAddress.url)
        (store, storeProblem) = LocalData.open()
        engine = SyncEngine(store: store, remote: ServerChanges(client: client))
    }

    var body: some Scene {
        WindowGroup {
            // Development screens: system components only, the real design comes later.
            TabView {
                Tab("Movimenti", systemImage: "list.bullet") {
                    MovementsView(
                        model: MovementsModel(
                            store: store, engine: engine, client: client, message: storeProblem))
                }
                Tab("Banche", systemImage: "building.columns") {
                    BanksView(model: BanksModel(client: client))
                }
            }
        }
    }
}
