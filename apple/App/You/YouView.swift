import SpiccioliCore
import SwiftUI

/// The things opened now and then, gathered off the tab bar: on the upper floor what the accounts
/// hold; on the sheet the accounts, banks, categories, rules, events, the tracking start, the
/// Satispay import and signing out.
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
            FloorScreen(title: "Tu", floor: .month, summary: accounts.total?.base.shown()) {
                balance
            } sheet: {
                sheet
            } actions: {
                ToolbarItem { HideAmountsBarButton() }
            }
            // The model outlives the screen: no stale notes.
            .onDisappear { accounts.message = nil }
            .navigationDestination(for: YouRoute.self) { route in
                if route == .accounts {
                    page(route)  // opened from a word, not from a row: nothing to grow from
                } else {
                    page(route).zoomDestination(route)
                }
            }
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
            // The banks' row says which permission to renew.
            .task { await banks.load() }
        }
        .zoomStack()
    }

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
    private func page(_ route: YouRoute) -> some View {
        switch route {
        case .accounts:
            AccountsView(
                model: accounts, banks: banks, movements: movements, categories: categories,
                imports: imports, showMovements: showMovements)
        case .account(let id):
            AccountDetailView(
                model: accounts, banks: banks, movements: movements, categories: categories,
                imports: imports, id: id, showMovements: showMovements)
        case .banks: BanksView(model: banks)
        case .categories: CategoriesView(model: categories)
        case .rules: RulesView(model: rules, categories: categories)
        case .events: EventsView(model: events)
        case .trackingStart: TrackingStartView(model: movements)
        }
    }

    // MARK: The upper floor

    /// What all the accounts hold, and how fresh that is.
    private var balance: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Text(balanceCaption).typeFont(.caption).foregroundStyle(.secondary)
            if let total = accounts.total {
                HeroAmount(money: total.base)
                if let others = OtherCurrencies.line(total.others) {
                    Text(others).typeFont(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    /// "Saldo dei conti · aggiornato 5 min fa".
    private var balanceCaption: String {
        let updated = accounts.lastUpdate.map { "aggiornato \(RelativeTime.ago($0))" }
        return ["Saldo dei conti", updated].compactMap(\.self).joined(separator: " · ")
    }

    // MARK: The sheet

    private var sheet: some View {
        VStack(alignment: .leading, spacing: 28) {
            if let message = accounts.message { Banner(problem: message) }
            section("Conti") {
                ForEach(largestAccounts, id: \.accountID) { share in
                    if let account = accounts.account(id: share.accountID) {
                        row(.account(account.id)) { accountLabel(account, share) }
                    }
                }
            } trailing: {
                NavigationLink(value: YouRoute.accounts) {
                    Text(allAccounts)
                        .font(AppFont.text(14, weight: .bold, relativeTo: .subheadline))
                        .foregroundStyle(Palette.accentText)
                        .padding(.vertical, Spacing.medium)  // room for the finger
                }
                .padding(.vertical, -Spacing.medium)
                .accessibilityLabel("Tutti i conti")
            }
            section("Gestisci") { managed }
            section("Impostazioni") { settings }
        }
        .buttonStyle(.row)
    }

    /// A stretch of the sheet: its title, then its rows with a hairline between them.
    private func section<Rows: View, Trailing: View>(
        _ title: String, @ViewBuilder rows: () -> Rows,
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) -> some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).typeStyle(.section).accessibilityAddTraits(.isHeader)
                Spacer(minLength: Spacing.small)
                trailing()
            }
            DividedRows(content: rows)
        }
    }

    /// A row that grows into the page it opens.
    private func row(_ route: YouRoute, @ViewBuilder label: () -> some View) -> some View {
        NavigationLink(value: route, label: label).zoomSource(route)
    }

    /// The three accounts that hold the most, in euro (cash nobody follows has no balance).
    private var largestAccounts: [BalanceShares.Share] {
        let counted = Set(accounts.counted.map(\.id))
        return BalanceShares.largest(
            accounts.balances.filter { counted.contains($0.key) },
            currency: accounts.baseCurrency, limit: 3)
    }

    /// An account: its icon, its name over a bar of its part of the total, its balance.
    private func accountLabel(_ account: Account, _ share: BalanceShares.Share) -> some View {
        HStack(spacing: Spacing.medium) {
            AccountMark(account: account, bank: banks.institution(of: account.connectionID))
            VStack(alignment: .leading, spacing: 6) {
                Text(account.displayName).typeStyle(.strong).lineLimit(1)
                shareBar(share.fraction)
            }
            Spacer(minLength: Spacing.small)
            MoneyText(money: share.balance)
                .font(AppFont.text(15)).fontWeight(.bold)
                .foregroundStyle(Palette.ink)
        }
        .padding(.vertical, Spacing.medium)
    }

    /// As long as `fraction` of its track, which is the same in every row: the bars compare.
    private func shareBar(_ fraction: Decimal) -> some View {
        let height: CGFloat = 5
        return Capsule().fill(Palette.fill)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    // Never shorter than a dot, or a small account would seem to hold nothing.
                    Capsule().fill(Palette.accentText)
                        .frame(
                            width: fraction > 0
                                ? max(height, proxy.size.width * Self.length(fraction)) : 0)
                }
            }
            .frame(maxWidth: 170)
            .frame(height: height)
            .accessibilityHidden(true)
    }

    /// Only a length on screen: money stays a Decimal.
    private static func length(_ fraction: Decimal) -> CGFloat {
        CGFloat(NSDecimalNumber(decimal: fraction).doubleValue)
    }

    /// "Tutti e 5"; with one account the page is still where a new one is added.
    private var allAccounts: String {
        let total = accounts.active.count
        return total > 1 ? "Tutti e \(total)" : "Apri"
    }

    /// The pages where I keep things in order.
    @ViewBuilder private var managed: some View {
        row(.banks) {
            ActionRowLabel(
                title: "Banche", systemImage: "building.columns", detail: banksDetail,
                tint: .cobalt, waiting: banks.toRenew.count, opensPage: true)
        }
        row(.categories) {
            ActionRowLabel(
                title: "Categorie", systemImage: "folder",
                detail: count(mainCategories, "principale", "principali"), tint: .peach,
                opensPage: true)
        }
        row(.rules) {
            ActionRowLabel(
                title: "Regole", systemImage: "sparkles",
                detail: count(rules.rules.count, "attiva", "attive"), tint: .lilac,
                opensPage: true)
        }
        row(.events) {
            ActionRowLabel(
                title: "Eventi", systemImage: "airplane",
                detail: count(activeEvents, "evento", "eventi"), tint: .butter, opensPage: true)
        }
    }

    /// How many banks are linked, or which permission to renew.
    private var banksDetail: String {
        let renew = banks.toRenew
        switch renew.count {
        case 0:
            return banks.connections.isEmpty
                ? "Nessuna collegata"
                : count(banks.connections.count, "collegata", "collegate")
        case 1: return "\(renew[0].institution) da rinnovare"
        default: return "\(renew.count) da rinnovare"
        }
    }

    /// Rarer things: where the tracking starts, the Satispay import, the lock, signing out.
    @ViewBuilder private var settings: some View {
        row(.trackingStart) {
            ActionRowLabel(
                title: "Traccio da", systemImage: "calendar",
                detail: movements.trackingStartText ?? "Da sempre", tint: .butter,
                opensPage: true)
        }
        Button {
            pickingFile = true
        } label: {
            ActionRowLabel(
                title: "Importa da Satispay", systemImage: "iphone",
                detail: lastSatispay.map { "Ultimo: \(RelativeTime.day($0))" }
                    ?? "Mai importato",
                tint: .rose, opensPage: true)
        }
        #if os(iOS)
            lockRow
        #endif
        #if DEBUG
            NavigationLink {
                DesignGallery()
            } label: {
                ActionRowLabel(
                    title: "Design system", systemImage: "paintpalette", tint: .lilac,
                    opensPage: true)
            }
        #endif
        Button {
            signingOut = true
        } label: {
            ActionRowLabel(
                title: Self.signOutTitle, systemImage: "rectangle.portrait.and.arrow.right",
                titleColor: Palette.destructive)
        }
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
    /// One account, straight from its row; Conti opens its own with `AccountRoute`.
    case account(UUID)
    case accounts, banks, categories, rules, events, trackingStart
}
