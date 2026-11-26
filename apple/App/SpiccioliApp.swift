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
    @State private var imports: SatispayImports
    @State private var summary: SummaryModel
    @State private var events: EventsModel
    @State private var weekReview: WeekReviewModel
    @State private var tab = AppTab.summary
    @State private var auth: AuthModel
    @Environment(\.scenePhase) private var scenePhase

    init() {
        (store, storeProblem) = LocalData.open()
        let uploads = LocalData.pendingUploads()
        let tokens = DeviceTokenStore()
        let auth = AuthModel(
            tokens: tokens, store: store, uploads: uploads, serverURL: ServerAddress.url)
        _auth = State(initialValue: auth)
        client = SpiccioliClient(
            serverURL: ServerAddress.url,
            auth: DeviceAuth(
                token: { tokens.current },
                onRejected: { token in await auth.tokenRejected(token) }))
        engine = SyncEngine(store: store, remote: ServerChanges(client: client))
        let categories = CategoriesModel(store: store, engine: engine)
        _categories = State(initialValue: categories)
        _rules = State(initialValue: RulesModel(store: store, engine: engine))
        let accounts = AccountsModel(store: store, engine: engine)
        _accounts = State(initialValue: accounts)
        let movements = MovementsModel(
            store: store, engine: engine, client: client, message: storeProblem)
        _movements = State(initialValue: movements)
        _events = State(
            initialValue: EventsModel(
                store: store, engine: engine, movements: movements, categories: categories,
                accounts: accounts))
        _summary = State(
            initialValue: SummaryModel(
                movements: movements, categories: categories, accounts: accounts))
        _weekReview = State(
            initialValue: WeekReviewModel(
                movements: movements, categories: categories, accounts: accounts))
        _imports = State(
            initialValue: SatispayImports(
                client: client, engine: engine, uploads: uploads))
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if auth.isSignedIn { tabs } else { SignInView(model: auth) }
            }
            .tint(Palette.accent)  // links, toggles, pickers: the app's colour (design system)
            // A Satispay export opened from another app ("Apri in…" / "Condividi"). Also when
            // signed out: the file waits on disk until a token is back.
            .onOpenURL { url in
                Task { await imports.receive(url) }
            }
            .alert(
                "Import Satispay",
                isPresented: Binding(
                    get: { imports.note != nil }, set: { if !$0 { imports.note = nil } })
            ) {
                Button("OK") {}
            } message: {
                Text(imports.note ?? "")
            }
        }
    }

    /// Shown once signed in: its tasks start the syncs, so nothing runs without a token.
    private var tabs: some View {
        // Development screens: system components only, the real design comes later.
        TabView(selection: $tab) {
            Tab("Riepilogo", systemImage: "chart.bar", value: .summary) {
                SummaryView(
                    model: summary, movements: movements, categories: categories, rules: rules,
                    accounts: accounts, weekReview: weekReview, imports: imports, events: events,
                    showInbox: { tab = .inbox })
            }
            Tab("Inbox", systemImage: "tray", value: .inbox) {
                InboxView(
                    model: movements, categories: categories, rules: rules, accounts: accounts)
            }
            .badge(movements.inboxCount)
            Tab("Movimenti", systemImage: "list.bullet", value: .movements) {
                MovementsView(
                    model: movements, categories: categories, rules: rules, accounts: accounts)
            }
            Tab("Conti", systemImage: "wallet.bifold", value: .accounts) {
                AccountsView(model: accounts, imports: imports, auth: auth)
            }
            Tab("Categorie", systemImage: "folder", value: .categories) {
                CategoriesView(model: categories, rules: rules)
            }
            Tab("Banche", systemImage: "building.columns", value: .banks) {
                BanksView(model: BanksModel(client: client))
            }
        }
        .task { await categories.observe() }
        .task { await accounts.observe() }
        // Here, not on a tab: the badge needs them whichever tab is open.
        .task { await movements.observe() }
        .task { await movements.observeSuggestions() }
        .task { await movements.observePeople() }
        .task { await events.observe() }
        .task { await events.observeTrips() }
        // The split editor picks events: it is opened from many screens, so they get the
        // model from here instead of passing it along.
        .environment(events)
        .task {
            await auth.recordOwnerIfUnknown(using: client)
            await imports.uploadPending()  // files shared while offline, before the pull
            await movements.syncNow()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await imports.uploadPending() } }
        }
    }
}

/// The app's tabs, so that a screen can open another one (Riepilogo → Inbox).
enum AppTab: Hashable {
    case summary, inbox, movements, accounts, categories, banks
}
