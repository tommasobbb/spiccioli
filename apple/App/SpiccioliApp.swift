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
    @State private var home: HomeLayoutModel
    @State private var weekReview: WeekReviewModel
    @State private var banks: BanksModel
    @State private var tab = AppTab.home
    /// The full form Spesa rapida opened with "Più dettagli".
    @State private var typing: TypedDraft?
    /// Spesa rapida, the + of Movimenti on the iPhone.
    @State private var quickAdding = false
    /// What Spesa rapida hands to the full form ("Più dettagli").
    @State private var moreDetails: TypedDraft?
    @State private var auth: AuthModel
    /// The app's toasts, shown over every screen.
    @State private var toasts: ToastCenter
    /// The pages open in Tu, so a banner can open Banche.
    @State private var youPath = NavigationPath()
    /// Movimenti's account chip, so an account's detail can open Movimenti on it.
    @State private var movementsAccount: UUID?
    #if os(iOS)
        /// Face ID, and the cover in the app switcher.
        @State private var appLock = AppLockModel()
    #endif
    @Environment(\.scenePhase) private var scenePhase

    init() {
        (store, storeProblem) = LocalData.open()
        let toasts = ToastCenter()
        _toasts = State(initialValue: toasts)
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
        _rules = State(initialValue: RulesModel(store: store, engine: engine, toasts: toasts))
        let accounts = AccountsModel(store: store, engine: engine)
        _accounts = State(initialValue: accounts)
        let movements = MovementsModel(
            store: store, engine: engine, client: client, toasts: toasts, message: storeProblem)
        _movements = State(initialValue: movements)
        _events = State(
            initialValue: EventsModel(
                store: store, engine: engine, movements: movements, categories: categories,
                accounts: accounts, toasts: toasts))
        _summary = State(
            initialValue: SummaryModel(
                movements: movements, categories: categories, accounts: accounts))
        _home = State(initialValue: HomeLayoutModel(store: store, engine: engine))
        _weekReview = State(
            initialValue: WeekReviewModel(
                movements: movements, categories: categories, accounts: accounts))
        _imports = State(
            initialValue: SatispayImports(
                client: client, engine: engine, uploads: uploads))
        _banks = State(initialValue: BanksModel(client: client))
        #if os(iOS)
            Self.tintTabBarBadges()
        #endif
    }

    #if os(iOS)
        /// SwiftUI's `.badge` has no colour of its own: the tab bar is UIKit underneath, and
        /// tangerine is the colour of what waits to be seen (design system). The default
        /// background keeps the system glass.
        private static func tintTabBarBadges() {
            let appearance = UITabBarAppearance()
            appearance.configureWithDefaultBackground()
            for layout in [
                appearance.stackedLayoutAppearance, appearance.inlineLayoutAppearance,
                appearance.compactInlineLayoutAppearance,
            ] {
                layout.normal.badgeBackgroundColor = UIColor(Palette.attention)
                layout.selected.badgeBackgroundColor = UIColor(Palette.attention)
            }
            UITabBar.appearance().standardAppearance = appearance
            UITabBar.appearance().scrollEdgeAppearance = appearance
        }
    #endif

    var body: some Scene {
        WindowGroup {
            Group {
                if auth.isSignedIn { tabs } else { SignInView(model: auth) }
            }
            .tint(Palette.accentText)  // links, toggles, pickers: the app's colour (design system)
            // A Satispay export opened from another app ("Apri in…" / "Condividi"). Also when
            // signed out: the file waits on disk until a token is back.
            .onOpenURL { url in
                Task { await imports.receive(url) }
            }
            // An import that went well is a toast; one with a problem is an alert, to be read.
            .onChange(of: imports.outcome) { _, outcome in
                if let outcome, !outcome.hasProblems { toasts.show(outcome.text) }
            }
            .alert(
                "Import Satispay",
                isPresented: Binding(
                    get: { imports.outcome?.hasProblems == true },
                    set: { if !$0 { imports.outcome = nil } })
            ) {
                Button("OK") {}
            } message: {
                Text(imports.outcome?.text ?? "")
            }
            .toastOverlay(toasts)
            .haptics(toasts)
            .environment(toasts)
            .launchSplash()
            #if os(iOS)
                .privacyCover(appLock)
                .environment(appLock)
            #endif
        }
        #if os(macOS)
            .commands {
                CommandGroup(after: .toolbar) {
                    Button(
                        AmountPrivacy.shared.isHidden ? "Mostra importi" : "Nascondi importi"
                    ) {
                        AmountPrivacy.shared.isHidden.toggle()
                    }
                    .keyboardShortcut("h", modifiers: [.command, .shift])
                }
            }
        #endif
    }

    /// Shown once signed in: its tasks start the syncs, so nothing runs without a token.
    /// Home · Inbox · Movimenti · Tu: the system tabs, a glass bar on the iPhone. Spesa rapida
    /// opens from Movimenti's +.
    private var tabs: some View {
        TabView(selection: $tab) {
            Tab(AppTab.home.title, systemImage: AppTab.home.systemImage, value: .home) {
                SummaryView(
                    model: summary, movements: movements, categories: categories, rules: rules,
                    accounts: accounts, weekReview: weekReview, imports: imports, events: events,
                    home: home, showInbox: { tab = .inbox }, showBanks: showBanks
                )
            }
            Tab(AppTab.inbox.title, systemImage: AppTab.inbox.systemImage, value: .inbox) {
                InboxView(
                    model: movements, categories: categories, rules: rules, accounts: accounts,
                    showMovements: { tab = .movements }, showBanks: showBanks
                )
            }
            .badge(movements.inboxCount)
            Tab(
                AppTab.movements.title, systemImage: AppTab.movements.systemImage,
                value: .movements
            ) {
                MovementsView(
                    model: movements, categories: categories, rules: rules, accounts: accounts,
                    account: $movementsAccount, showBanks: showBanks,
                    quickAdd: { quickAdding = true }
                )
            }
            Tab(AppTab.you.title, systemImage: AppTab.you.systemImage, value: .you) {
                YouView(
                    accounts: accounts, categories: categories, rules: rules, events: events,
                    banks: banks, movements: movements, imports: imports, auth: auth,
                    path: $youPath,
                    showMovements: { account in
                        movementsAccount = account
                        tab = .movements
                    }
                )
            }
        }
        #if os(iOS)
            // Scrolling down shrinks the glass bar to the open tab; scrolling up brings it back.
            .tabBarMinimizeBehavior(.onScrollDown)
        #endif
        .sheet(
            isPresented: $quickAdding,
            onDismiss: {
                // "Più dettagli": the full form opens once Spesa rapida has gone.
                typing = moreDetails
                moreDetails = nil
            }
        ) {
            QuickAddView(movements: movements, accounts: accounts, categories: categories) {
                moreDetails = $0
                quickAdding = false
            }
        }
        .sheet(item: $typing) { draft in
            NavigationStack {
                TypedMovementView(
                    model: movements, accounts: accounts, categories: categories, draft: draft)
            }
        }
        .task { await categories.observe() }
        .task { await accounts.observe() }
        // Here, not on a tab: the badge needs them whichever tab is open.
        .task { await movements.observe() }
        .task { await movements.observeSuggestions() }
        .task { await movements.observePeople() }
        .task { await movements.observeTrackingWindow() }
        .task { await home.observe() }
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
            guard phase == .active else { return }
            Task {
                await imports.uploadPending()
                await movements.syncIfStale()
            }
        }
        // "Sei offline": sync again as soon as the network is back.
        .task {
            for await online in NetworkWatch.paths() where online && movements.isOffline {
                await movements.syncNow()
            }
        }
    }

    /// Tu → Banche, where an expired permission is renewed.
    private func showBanks() {
        tab = .you
        youPath = NavigationPath([YouRoute.banks])
    }
}

/// The app's tabs, so that a screen can open another one (Riepilogo → Inbox). The rarer screens
/// (accounts, banks, categories, rules, events) open from Tu.
enum AppTab: Hashable {
    case home, inbox, movements, you

    var title: String {
        switch self {
        case .home: "Home"
        case .inbox: "Inbox"
        case .movements: "Movimenti"
        case .you: "Tu"
        }
    }

    var systemImage: String {
        switch self {
        case .home: "house"
        case .inbox: "tray"
        case .movements: "list.bullet"
        case .you: "person.crop.circle"
        }
    }
}
