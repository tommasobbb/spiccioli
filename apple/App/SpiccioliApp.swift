import SpiccioliAPI
import SwiftUI

@main
struct SpiccioliApp: App {
    private let client = SpiccioliClient(serverURL: ServerAddress.url)

    var body: some Scene {
        WindowGroup {
            // Development screens: system components only, the real design comes later.
            TabView {
                Tab("Movimenti", systemImage: "list.bullet") {
                    MovementsView(model: MovementsModel(client: client))
                }
                Tab("Banche", systemImage: "building.columns") {
                    BanksView(model: BanksModel(client: client))
                }
            }
        }
    }
}
