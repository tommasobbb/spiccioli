import SpiccioliCore
import SwiftUI

/// The things opened now and then, gathered off the tab bar: accounts, banks, categories, rules,
/// events, the Satispay import and signing out.
struct YouView: View {
    let accounts: AccountsModel
    let categories: CategoriesModel
    let rules: RulesModel
    let events: EventsModel
    let banks: BanksModel
    let movements: MovementsModel
    let imports: SatispayImports
    let auth: AuthModel
    @State private var pickingFile = false
    @State private var signingOut = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Tu").typeStyle(.title)
                        .padding(.top, Spacing.tight)
                    NavigationLink(value: YouRoute.accounts) { balanceCard }
                    LazyVGrid(columns: Self.grid, spacing: Spacing.medium) {
                        banksTile
                        tile(
                            .categories, "Categorie",
                            detail: count(mainCategories, "principale", "principali"),
                            systemImage: "folder")
                        tile(
                            .rules, "Regole", detail: count(rules.rules.count, "attiva", "attive"),
                            systemImage: "sparkles")
                        tile(
                            .events, "Eventi", detail: count(activeEvents, "evento", "eventi"),
                            systemImage: "airplane")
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
            AccountsView(model: accounts, banks: banks, movements: movements, imports: imports)
        case .banks: BanksView(model: banks)
        case .categories: CategoriesView(model: categories)
        case .rules: RulesView(model: rules, categories: categories)
        case .events: EventsView(model: events)
        }
    }

    // MARK: Cards

    /// The accent card on top: what all the accounts hold, and how fresh that is.
    private var balanceCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Saldo dei conti")
                .font(AppFont.text(13, weight: .bold, relativeTo: .subheadline))
                .opacity(0.85)
            if let total = accounts.total {
                HeroAmount(money: total.base, size: 44)
                    .padding(.top, Spacing.tight)
                if let others = OtherCurrencies.line(total.others) {
                    Text(others)
                        .font(AppFont.text(13, weight: .bold, relativeTo: .subheadline))
                        .opacity(0.85)
                        .padding(.top, Spacing.tight)
                }
            }
            Text("\(freshness) \(Image(systemName: "chevron.right"))")
                .font(AppFont.text(13, weight: .bold, relativeTo: .subheadline))
                .padding(.top, 6)
        }
        .padding(.trailing, 48)  // clear of the coin
        .card(.accent)
        .overlay(alignment: .topTrailing) {
            Doodle.coin(size: 36)
                .rotationEffect(.degrees(12))
                .padding(.top, Spacing.regular)
                .padding(.trailing, Spacing.screen)
        }
    }

    /// "5 conti · aggiornato 10 min fa".
    private var freshness: String {
        let accountCount = count(accounts.active.count, "conto", "conti")
        guard let last = accounts.lastUpdate else { return accountCount }
        return "\(accountCount) · aggiornato \(RelativeTime.ago(last))"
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
            .banks, "Banche", detail: detail, systemImage: "building.columns",
            attention: renew.count)
    }

    private func tile(
        _ route: YouRoute, _ title: String, detail: String, systemImage: String,
        attention: Int = 0
    ) -> some View {
        NavigationLink(value: route) {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Image(systemName: systemImage)
                        .font(.system(size: 22, weight: .medium))
                        .frame(height: 24)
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
            Button {
                pickingFile = true
            } label: {
                ActionRowLabel(
                    title: "Importa da Satispay", systemImage: "iphone",
                    detail: lastSatispay.map { "Ultimo: \(RelativeTime.day($0))" }
                        ?? "Mai importato",
                    opensPage: true)
            }
            #if DEBUG
                Divider().overlay(Palette.hairline)
                NavigationLink {
                    DesignGallery()
                } label: {
                    ActionRowLabel(
                        title: "Design system", systemImage: "paintpalette", opensPage: true)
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
private enum YouRoute: Hashable {
    case accounts, banks, categories, rules, events
}

/// An accent symbol on cobalt-soft: the icon of an action or a place to go.
private struct ActionIcon: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(Palette.accent)
            .frame(width: 38, height: 38)
            .background(Palette.accentSoft, in: .rect(cornerRadius: 12))
    }
}

/// A row of the actions card: icon, title, an optional line under it, and a chevron when it
/// opens something.
private struct ActionRowLabel: View {
    let title: String
    let systemImage: String
    var detail: String?
    var titleColor = Palette.ink
    var opensPage = false

    var body: some View {
        HStack(spacing: Spacing.medium) {
            ActionIcon(systemImage: systemImage)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).foregroundStyle(titleColor).typeStyle(.strong)
                if let detail {
                    Text(detail)
                        .font(AppFont.text(12.5, weight: .medium, relativeTo: .caption))
                        .foregroundStyle(Palette.muted)
                }
            }
            Spacer(minLength: 0)
            if opensPage {
                Image(systemName: "chevron.right")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 20)
            }
        }
        .padding(.vertical, Spacing.medium)
        .contentShape(.rect)
    }
}
