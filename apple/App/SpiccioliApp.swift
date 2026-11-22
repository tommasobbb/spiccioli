import SpiccioliAPI
import SpiccioliStore
import SwiftUI

@main
struct SpiccioliApp: App {
    private let client: SpiccioliClient
    private let store: LocalStore
    private let engine: SyncEngine
    private let storeProblem: String?
    /// Shared by every tab: movements show and pick categories too.
    @State private var categories: CategoriesModel
    @State private var rules: RulesModel
    @State private var accounts: AccountsModel
    /// Shared by the Inbox and the movements list: the same movements, the same suggestions.
    @State private var movements: MovementsModel

    init() {
        client = SpiccioliClient(serverURL: ServerAddress.url)
        (store, storeProblem) = LocalData.open()
        engine = SyncEngine(store: store, remote: ServerChanges(client: client))
        _categories = State(initialValue: CategoriesModel(store: store, engine: engine))
        _rules = State(initialValue: RulesModel(store: store, engine: engine))
        _accounts = State(initialValue: AccountsModel(store: store, engine: engine))
        _movements = State(
            initialValue: MovementsModel(
                store: store, engine: engine, client: client, message: storeProblem))
    }

    var body: some Scene {
        WindowGroup {
            // Development screens: system components only, the real design comes later.
            TabView {
                Tab("Inbox", systemImage: "tray") {
                    InboxView(
                        model: movements, categories: categories, rules: rules, accounts: accounts)
                }
                .badge(movements.inboxCount)
                Tab("Movimenti", systemImage: "list.bullet") {
                    MovementsView(
                        model: movements, categories: categories, rules: rules, accounts: accounts)
                }
                Tab("Conti", systemImage: "wallet.bifold") {
                    AccountsView(model: accounts)
                }
                Tab("Categorie", systemImage: "folder") {
                    CategoriesView(model: categories, rules: rules)
                }
                Tab("Banche", systemImage: "building.columns") {
                    BanksView(model: BanksModel(client: client))
                }
            }
            .task { await categories.observe() }
            .task { await accounts.observe() }
            // Here, not on a tab: the badge needs them whichever tab is open.
            .task { await movements.observe() }
            .task { await movements.observeSuggestions() }
            .task { await movements.syncNow() }
        }
    }
}
