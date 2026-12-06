import SpiccioliCore
import SwiftUI

/// The things opened now and then, gathered off the tab bar: accounts, banks, categories, rules,
/// events, the tracking start, the Satispay import and signing out.
struct YouView: View {
    let accounts: AccountsModel
    let categories: CategoriesModel
    let rules: RulesModel
    let events: EventsModel
    let banks: BanksModel
    let movements: MovementsModel
    let imports: SatispayImports
    let auth: AuthModel
    /// The pages open in Tu: the app opens Banche from a banner elsewhere.
    @Binding var path: NavigationPath
    /// An account's "Tutti in Movimenti": the Movimenti tab on that account.
    let showMovements: (UUID) -> Void
    @State private var pickingFile = false
    @State private var signingOut = false
    #if os(iOS)
        @Environment(AppLockModel.self) private var appLock
    #endif

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Tu").typeStyle(.title)
                        .padding(.top, Spacing.tight)
                    NavigationLink(value: YouRoute.accounts) { balanceCard }
                        // Over the link, not in it: a button inside a link is not reliable.
                        .overlay(alignment: .bottomTrailing) {
                            HideAmountsButton().padding(Spacing.small)
                        }
                    LazyVGrid(columns: Self.grid, spacing: Spacing.medium) {
                        banksTile
                        tile(
                            .categories, "Categorie",
                            detail: count(mainCategories, "principale", "principali"),
                            systemImage: "folder", tint: .peach)
                        tile(
                            .rules, "Regole", detail: count(rules.rules.count, "attiva", "attive"),
                            systemImage: "sparkles", tint: .lilac)
                        tile(
                            .events, "Eventi", detail: count(activeEvents, "evento", "eventi"),
                            systemImage: "airplane", tint: .butter)
                    }
                    actions
                }
                .buttonStyle(.plain)  // links keep the cards' colours, not the tint
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.small)
            }
            .background(Palette.background)
            .navigationTitle("Tu")  // the back button's menu and the Mac's window
            #if os(iOS)
                // The title is in the page, as in the mockup: no bar on the root.
                .toolbar(.hidden, for: .navigationBar)
            #endif
            .navigationDestination(for: YouRoute.self) { destination($0) }
            // An event opens its detail, whose movements open by id (as in the Riepilogo).
            .navigationDestination(for: EventRoute.self) { route in
                EventDetailView(model: events, eventID: route.eventID)
            }
            .navigationDestination(for: UUID.self) { id in
                MovementDetailView(
                    model: movements, categories: categories, rules: rules, accounts: accounts,
                    id: id)
            }
            .confirmationDialog("Uscire da questo dispositivo?", isPresented: $signingOut) {
                Button("Esci", role: .destructive) { Task { await auth.signOut() } }
            } message: {
                Text(
                    "Il codice smette di funzionare: per rientrare ne serve uno nuovo. I dati restano."
                )
            }
            .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.satispayExport]) {
                if case .success(let url) = $0 { Task { await imports.receive(url) } }
            }
            // The rules' count; the Regole screen follows them on its own as well.
            .task { await rules.observe() }
            // The banks tile says which permission to renew.
            .task { await banks.load() }
        }
    }

    private static let grid = [
        GridItem(.flexible(), spacing: Spacing.medium), GridItem(.flexible()),
    ]

    private var mainCategories: Int {
        CategoryKind.allCases.reduce(0) { $0 + categories.tree.roots($1).count }
    }

    private var activeEvents: Int { events.events.count { !$0.isArchived } }

    /// The day of the last Satispay movement: the export imported last.
    private var lastSatispay: CalendarDay? {
        movements.lastPaymentDay(
            on: Set(accounts.accounts.filter { $0.type == .satispay }.map(\.id)))
    }

    @ViewBuilder
    private func destination(_ route: YouRoute) -> some View {
        switch route {
        case .accounts:
            AccountsView(
                model: accounts, banks: banks, movements: movements, categories: categories,
                imports: imports, showMovements: showMovements)
        case .banks: BanksView(model: banks)
        case .categories: CategoriesView(model: categories)
        case .rules: RulesView(model: rules, categories: categories)
        case .events: EventsView(model: events)
        case .trackingStart: TrackingStartView(model: movements)
        }
    }

    // MARK: Cards

    /// The card on top (`HeroCard`): what all the accounts hold on cobalt, and how fresh that
    /// is; below, the accounts that hold the most, each with its icon and its part of the total.
    private var balanceCard: some View {
        HeroCard {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    HeroLabel("Saldo dei conti")
                    Spacer(minLength: Spacing.small)
                    if let last = accounts.lastUpdate {
                        HeroLabel("aggiornato \(RelativeTime.ago(last))")
                    }
                }
                if let total = accounts.total {
                    HeroAmount(money: total.base, size: 44)
                        .padding(.top, Spacing.tight)
                    if let others = OtherCurrencies.line(total.others) {
                        HeroLabel(others).padding(.top, 2)
                    }
                }
            }
        } bottom: {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(largestAccounts, id: \.accountID) { share in
                    if let account = accounts.account(id: share.accountID) {
                        accountRow(account, share)
                    }
                }
                Text("\(allAccounts) \(Image(systemName: "chevron.right"))")
                    .font(AppFont.text(13, weight: .bold, relativeTo: .subheadline))
                    .padding(.trailing, 44)  // clear of the eye
            }
        }
    }

    /// The three accounts that hold the most, in euro (cash nobody follows has no balance).
    private var largestAccounts: [BalanceShares.Share] {
        let counted = Set(accounts.counted.map(\.id))
        return BalanceShares.largest(
            accounts.balances.filter { counted.contains($0.key) },
            currency: accounts.baseCurrency, limit: 3)
    }

    /// An account: its icon, its name over a bar of its part of the total, its balance.
    private func accountRow(_ account: Account, _ share: BalanceShares.Share) -> some View {
        HStack(spacing: Spacing.medium) {
            AccountMark(account: account, bank: banks.institution(of: account.connectionID))
            VStack(alignment: .leading, spacing: 6) {
                Text(account.displayName).typeStyle(.strong).lineLimit(1)
                Capsule().fill(Palette.fill)
                    .overlay(alignment: .leading) {
                        GeometryReader { proxy in
                            Capsule().fill(Palette.accentText)
                                .frame(width: proxy.size.width * Self.length(share.fraction))
                        }
                    }
                    .frame(height: 5)
                    .accessibilityHidden(true)
            }
            Spacer(minLength: Spacing.small)
            MoneyText(money: share.balance).fontWeight(.bold).foregroundStyle(Palette.ink)
        }
    }

    /// Only a length on screen: money stays a Decimal.
    private static func length(_ fraction: Decimal) -> CGFloat {
        CGFloat(NSDecimalNumber(decimal: fraction).doubleValue)
    }

    /// "Tutti e 5 i conti", or "1 conto".
    private var allAccounts: String {
        let total = accounts.active.count
        return total == 1 ? "1 conto" : "Tutti e \(total) i conti"
    }

    /// Banks: how many are linked, or which permission to renew (with an orange count).
    private var banksTile: some View {
        let renew = banks.toRenew
        let detail =
            switch renew.count {
            case 0:
                banks.connections.isEmpty
                    ? "Nessuna collegata"
                    : count(banks.connections.count, "collegata", "collegate")
            case 1: "\(renew[0].institution) da rinnovare"
            default: "\(renew.count) da rinnovare"
            }
        return tile(
            .banks, "Banche", detail: detail, systemImage: "building.columns", tint: .cobalt,
            attention: renew.count)
    }

    private func tile(
        _ route: YouRoute, _ title: String, detail: String, systemImage: String,
        tint: CategoryPastel, attention: Int = 0
    ) -> some View {
        NavigationLink(value: route) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .top) {
                    ActionIcon(systemImage: systemImage, tint: tint)
                    Spacer()
                    if attention > 0 { Pill(title: "\(attention)", tone: .attention) }
                }
                Text(title)
                    .font(AppFont.text(13.5, weight: .bold, relativeTo: .subheadline))
                    .padding(.top, 10)
                Text(detail).typeStyle(.caption).lineLimit(1)
            }
            .foregroundStyle(Palette.ink)
            .card()
        }
    }

    /// Rarer actions, one per row.
    private var actions: some View {
        VStack(spacing: 0) {
            NavigationLink(value: YouRoute.trackingStart) {
                ActionRowLabel(
                    title: "Traccio da", systemImage: "calendar",
                    detail: movements.trackingStartText ?? "Da sempre", tint: .butter,
                    opensPage: true)
            }
            #if os(iOS)
                Divider().overlay(Palette.hairline)
                lockRow
            #endif
            Divider().overlay(Palette.hairline)
            Button {
                pickingFile = true
            } label: {
                ActionRowLabel(
                    title: "Importa da Satispay", systemImage: "iphone",
                    detail: lastSatispay.map { "Ultimo: \(RelativeTime.day($0))" }
                        ?? "Mai importato",
                    tint: .rose, opensPage: true)
            }
            #if DEBUG
                Divider().overlay(Palette.hairline)
                NavigationLink {
                    DesignGallery()
                } label: {
                    ActionRowLabel(
                        title: "Design system", systemImage: "paintpalette", tint: .lilac,
                        opensPage: true)
                }
            #endif
            Divider().overlay(Palette.hairline)
            Button {
                signingOut = true
            } label: {
                ActionRowLabel(
                    title: Self.signOutTitle, systemImage: "rectangle.portrait.and.arrow.right",
                    titleColor: Palette.destructive)
            }
        }
        .padding(.horizontal, Spacing.regular)  // separators start at the text's edge
        .card(padding: 0)
    }

    #if os(iOS)
        private var lockRow: some View {
            Toggle(
                isOn: Binding(
                    get: { appLock.isEnabled },
                    set: { enabled in Task { await appLock.setEnabled(enabled) } })
            ) {
                ActionRowLabel(
                    title: "Blocca con Face ID", systemImage: "faceid",
                    detail: "All'avvio e dopo un minuto fuori", tint: .mint)
            }
            .tint(Palette.accent)
            .alert(
                "Blocco non attivato",
                isPresented: Binding(
                    get: { appLock.message != nil }, set: { if !$0 { appLock.message = nil } })
            ) {
                Button("OK") {}
            } message: {
                Text(appLock.message ?? "")
            }
        }
    #endif

    private static var signOutTitle: String {
        #if os(macOS)
            "Esci da questo Mac"
        #else
            "Esci da questo iPhone"
        #endif
    }

    /// "1 regola", "3 regole".
    private func count(_ number: Int, _ one: String, _ many: String) -> String {
        "\(number) \(number == 1 ? one : many)"
    }
}

/// The pages Tu opens.
enum YouRoute: Hashable {
    case accounts, banks, categories, rules, events, trackingStart
}
