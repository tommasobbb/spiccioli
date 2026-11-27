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
                VStack(spacing: Spacing.regular) {
                    NavigationLink(value: YouRoute.accounts) { accountsCard }
                    LazyVGrid(columns: Self.grid, spacing: Spacing.regular) {
                        tile(
                            .banks, "Banche", detail: "Collega e rinnova",
                            systemImage: "building.columns")
                        tile(
                            .categories, "Categorie",
                            detail: count(mainCategories, "principale", "principali"),
                            systemImage: "folder")
                        tile(
                            .rules, "Regole", detail: count(rules.rules.count, "regola", "regole"),
                            systemImage: "wand.and.stars")
                        tile(
                            .events, "Eventi", detail: count(activeEvents, "evento", "eventi"),
                            systemImage: "suitcase")
                    }
                    actions
                }
                .buttonStyle(.plain)  // links keep the cards' colours, not the tint
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.regular)
            }
            .background(Palette.background)
            .navigationTitle("Tu")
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
        }
    }

    private static let grid = [
        GridItem(.flexible(), spacing: Spacing.regular), GridItem(.flexible()),
    ]

    private var mainCategories: Int {
        CategoryKind.allCases.reduce(0) { $0 + categories.tree.roots($1).count }
    }

    private var activeEvents: Int { events.events.count { !$0.isArchived } }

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

    /// The accent card on top: accounts are what the rest is about.
    private var accountsCard: some View {
        let manual = accounts.active.count(where: \.isManual)
        return HStack(alignment: .center, spacing: Spacing.medium) {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                Text("Conti")
                    .font(TypeStyle.label.font).tracking(TypeStyle.label.tracking)
                    .textCase(.uppercase)
                    .opacity(0.8)
                // White from the card, so the type roles' fonts without their ink colour.
                Text(count(accounts.active.count, "conto attivo", "conti attivi"))
                    .font(TypeStyle.section.font).tracking(TypeStyle.section.tracking)
                Text("\(manual) a mano")
                    .font(TypeStyle.caption.font)
                    .opacity(0.8)
            }
            Spacer()
            Image(systemName: "wallet.bifold")
                .font(.system(size: 22, weight: .semibold))
                .frame(width: 48, height: 48)
                .background(Palette.onAccent.opacity(0.18), in: .circle)
            Image(systemName: "chevron.right")
                .font(.system(size: 14, weight: .bold))
                .opacity(0.8)
        }
        .card(.accent)
    }

    private func tile(
        _ route: YouRoute, _ title: String, detail: String, systemImage: String
    ) -> some View {
        NavigationLink(value: route) {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                ActionIcon(systemImage: systemImage)
                Spacer(minLength: Spacing.medium)
                Text(title).typeStyle(.cardTitle)
                Text(detail).typeStyle(.caption).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading)
            .card()
        }
    }

    /// Rarer actions, one per row.
    private var actions: some View {
        VStack(spacing: 0) {
            actionRow("Importa da Satispay", systemImage: "square.and.arrow.down") {
                pickingFile = true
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
            actionRow("Esci", systemImage: "rectangle.portrait.and.arrow.right") {
                signingOut = true
            }
        }
        .card(padding: Spacing.small)
    }

    private func actionRow(
        _ title: String, systemImage: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) { ActionRowLabel(title: title, systemImage: systemImage) }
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
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Palette.accent)
            .frame(width: 36, height: 36)
            .background(Palette.accentSoft, in: .rect(cornerRadius: Radius.small - 2))
    }
}

private struct ActionRowLabel: View {
    let title: String
    let systemImage: String
    /// A chevron for a page; an action (import, sign out) has none.
    var opensPage = false

    var body: some View {
        HStack(spacing: Spacing.medium) {
            ActionIcon(systemImage: systemImage)
            Text(title).typeStyle(.strong)
            Spacer()
            if opensPage {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.muted)
            }
        }
        .padding(Spacing.small)
        .contentShape(.rect)
    }
}
