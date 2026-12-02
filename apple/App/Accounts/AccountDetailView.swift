import SpiccioliCore
import SwiftUI

/// One account: its balance with the action that refreshes it (count the cash, import a
/// Satispay export), its latest movements, and, for a manual one, name, "Seguo i contanti" and
/// archive. Built from Conti's look: the mockup has no screen of its own for it.
struct AccountDetailView: View {
    let model: AccountsModel
    let banks: BanksModel
    let movements: MovementsModel
    let categories: CategoriesModel
    let imports: SatispayImports
    let id: UUID
    /// "Tutti in Movimenti": the Movimenti tab on this account.
    let showMovements: (UUID) -> Void
    @State private var name = ""
    @State private var counting = false
    @State private var pickingFile = false

    /// How many movements the detail shows before "Tutti in Movimenti".
    private static let recentShown = 5

    var body: some View {
        if let account = model.account(id: id) {
            detail(of: account)
        } else {
            EmptyState(title: "Conto non più disponibile", text: "È stato tolto.")
                .frame(maxHeight: .infinity)
                .background(Palette.background)
        }
    }

    private func detail(of account: Account) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let message = model.message {
                    Banner(problem: message)
                }
                balanceCard(account)
                recent(account)
                nameCard(account)
                if account.isManual, account.type == .cash { trackingCard(account) }
                detailsCard(account)
                if account.isManual { archive(account) }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.small)
        }
        .background(Palette.background)
        .screenTitle(account.displayName)
        .onAppear { name = account.displayName }
        .onDisappear { model.rename(account, to: name) }
        .sheet(isPresented: $counting) { CountCashView(model: model, account: account) }
        .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.satispayExport]) {
            if case .success(let url) = $0 { Task { await imports.receive(url) } }
        }
    }

    // MARK: Balance

    /// The mark and the type, the balance big, how fresh it is, and the action.
    private func balanceCard(_ account: Account) -> some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            HStack(spacing: Spacing.medium) {
                mark(account)
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.type.label).typeStyle(.label)
                    Text(freshness(of: account, accounts: model, movements: movements))
                        .typeStyle(.caption)
                        .lineLimit(1)
                }
            }
            if account.isUntrackedCash {
                Text("Non segui i contanti: quello che prelevi conta già come speso.")
                    .typeStyle(.body)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let balance = model.balances[account.id] {
                HeroAmount(money: balance, size: 44).foregroundStyle(Palette.ink)
            } else {
                Text("Saldo non ancora noto").typeStyle(.strong)
            }
            action(account)
        }
        .card()
    }

    @ViewBuilder private func mark(_ account: Account) -> some View {
        if account.feed == .bank {
            BankMark(name: banks.institution(of: account.connectionID) ?? account.displayName)
        } else {
            CategoryBadge(look: account.type.look)
        }
    }

    /// Cash: "Conta" in blue, it is counted most. Meal vouchers and other manual balances:
    /// "Conta", quiet. Satispay: "Importa".
    @ViewBuilder private func action(_ account: Account) -> some View {
        if account.type == .satispay {
            Button("Importa da Satispay") { pickingFile = true }
                .buttonStyle(.ghost(.regular, fullWidth: true))
        } else if account.isManual, !account.isUntrackedCash {
            let count = Button("Conta") { counting = true }
            if account.type == .cash {
                count.buttonStyle(.primary(.regular, fullWidth: true))
            } else {
                count.buttonStyle(.ghost(.regular, fullWidth: true))
            }
        }
    }

    // MARK: Movements

    /// The latest movements, each opening its detail, and "Tutti in Movimenti" for the rest.
    @ViewBuilder private func recent(_ account: Account) -> some View {
        let recent = MovementList.recent(
            of: movements.shown, account: account.id, limit: Self.recentShown)
        Text("Ultimi movimenti").typeStyle(.section).padding(.top, Spacing.small)
        VStack(spacing: 0) {
            if recent.blocks.isEmpty {
                Text("Ancora nessun movimento.")
                    .typeStyle(.body)
                    .foregroundStyle(Palette.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .rowPadding()
            }
            DividedRows {
                ForEach(recent.blocks) { block in
                    NavigationLink(value: block.id) {
                        MovementRow(
                            block: block, categories: categories, accounts: model
                        )
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            if recent.count > recent.blocks.count {
                Divider().overlay(Palette.hairline)
                Button("Tutti e \(recent.count) in Movimenti") { showMovements(account.id) }
                    .font(AppFont.text(14, weight: .bold, relativeTo: .subheadline))
                    .foregroundStyle(Palette.accentText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .rowPadding()
                    .buttonStyle(.plain)
            }
        }
        .card(padding: Spacing.regular)
    }

    /// Every account: the name is mine, bank and Satispay ones too.
    private func nameCard(_ account: Account) -> some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Text("Nome").typeStyle(.label)
            TextField(account.displayName, text: $name)
                .font(AppFont.text(16, weight: .semibold))
                .inputField(height: 52)
                .onSubmit { model.rename(account, to: name) }
        }
        .padding(.top, Spacing.small)
    }

    // MARK: Manual accounts

    private func trackingCard(_ account: Account) -> some View {
        Toggle(
            isOn: Binding(
                get: { account.isTracked }, set: { model.setTracked(account, $0) })
        ) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Seguo i contanti").typeStyle(.strong)
                Text(
                    account.isTracked
                        ? "Segni le spese in contanti o li conti ogni tanto."
                        : "Quello che prelevi conta come speso il giorno del prelievo. "
                            + "Le spese segnate qui non contano nel Riepilogo; "
                            + "rimborsi ed entrate sì."
                )
                .typeStyle(.caption)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(Palette.accent)
        .card()
    }

    // MARK: Details and archive

    private func detailsCard(_ account: Account) -> some View {
        VStack(spacing: 0) {
            KeyValueRow("Tipo", divider: false) { Text(account.type.label) }
            KeyValueRow("Valuta") { Text(account.currency) }
            if account.feed == .bank, let bank = banks.institution(of: account.connectionID) {
                KeyValueRow("Banca") { Text(bank) }
            }
        }
        .padding(.vertical, -6)  // the rows' own 10 pt sit inside the card's 16 pt
        .card(padding: Spacing.regular)
    }

    private func archive(_ account: Account) -> some View {
        VStack(spacing: Spacing.small) {
            Button(account.isArchived ? "Ripristina" : "Archivia") {
                model.setArchived(account, !account.isArchived)
            }
            .buttonStyle(.ghost(.regular, fullWidth: true))
            Text("Archiviato non compare più tra i conti, ma i suoi movimenti restano.")
                .typeStyle(.caption)
                .multilineTextAlignment(.center)
        }
        .padding(.top, Spacing.small)
    }
}
