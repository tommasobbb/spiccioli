import SpiccioliCore
import SwiftUI
import UniformTypeIdentifiers

/// An account of the list to open (a typed value: the Tu stack also opens movements by UUID).
struct AccountRoute: Hashable {
    let accountID: UUID
}

/// Every account with its balance, opened from Tu: the total on top, then the accounts that
/// update on their own (banks) and those I keep up to date (cash, meal vouchers, Satispay), each
/// with its action at hand. Banks are linked from Banche.
struct AccountsView: View {
    let model: AccountsModel
    let banks: BanksModel
    let movements: MovementsModel
    let categories: CategoriesModel
    let imports: SatispayImports
    /// An account's "Tutti in Movimenti": the Movimenti tab on that account.
    let showMovements: (UUID) -> Void
    @State private var adding = false
    @State private var pickingFile = false
    @State private var showingArchived = false
    /// The account whose cash I am counting.
    @State private var counting: Account?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let message = model.message {
                    Banner(problem: message)
                }
                total
                group("Si aggiornano da soli", model.active.filter { $0.feed == .bank }) {
                    bankRow($0)
                }
                group("Li aggiorni tu", model.active.filter { $0.feed != .bank }) {
                    keptRow($0)
                }
                archived
            }
            .buttonStyle(.plain)
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.small)
        }
        .background(Palette.background)
        .screenTitle("Conti")
        .onDisappear { model.message = nil }  // the model outlives the screen: no stale notes
        .navigationDestination(for: AccountRoute.self) { route in
            AccountDetailView(
                model: model, banks: banks, movements: movements, categories: categories,
                imports: imports, id: route.accountID, showMovements: showMovements)
        }
        .toolbar {
            Button("Nuovo conto", systemImage: "plus") { adding = true }
        }
        .sheet(isPresented: $adding) {
            NavigationStack { NewAccountView(model: model) }
        }
        .sheet(item: $counting) { CountCashView(model: model, account: $0) }
        .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.satispayExport]) {
            if case .success(let url) = $0 { Task { await imports.receive(url) } }
        }
    }

    /// "In tutto": the accounts' balances in euro, other currencies on a line of their own.
    @ViewBuilder private var total: some View {
        if let total = model.total {
            VStack(spacing: Spacing.tight) {
                Text("In tutto").typeStyle(.label)
                HeroAmount(money: total.base, size: 46).foregroundStyle(Palette.ink)
                    .overlay(alignment: .topTrailing) {
                        // As on Tu's accounts card.
                        Doodle.coin(size: 32).rotationEffect(.degrees(12)).offset(x: 34, y: -14)
                    }
                Doodle.squiggle(width: 56)
                if let others = OtherCurrencies.line(total.others) {
                    Text(others).typeStyle(.caption)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private func group<Row: View>(
        _ title: String, _ accounts: [Account], @ViewBuilder row: @escaping (Account) -> Row
    ) -> some View {
        if !accounts.isEmpty {
            Text(title).typeStyle(.section).padding(.top, 10)
            VStack(spacing: 0) {
                ForEach(Array(accounts.enumerated()), id: \.element.id) { index, account in
                    if index > 0 { Divider().overlay(Palette.hairline) }
                    row(account)
                }
            }
            .padding(.horizontal, Spacing.regular)  // separators start at the text's edge
            .card(padding: 0)
        }
    }

    /// A bank's account: its name, then its bank, its type, its currency when it is not the
    /// base one and when the bank last told its balance. Three Revolut accounts read apart.
    private func bankRow(_ account: Account) -> some View {
        let bank = banks.institution(of: account.connectionID)
        return NavigationLink(value: AccountRoute(accountID: account.id)) {
            HStack(spacing: Spacing.medium) {
                BankMark(name: bank ?? account.displayName)
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.displayName).typeStyle(.strong).lineLimit(1)
                    Text(bankDetails(of: account, bank: bank)).typeStyle(.caption).lineLimit(1)
                }
                Spacer(minLength: Spacing.small)
                if let balance = model.balances[account.id] {
                    MoneyText(money: balance).fontWeight(.bold).foregroundStyle(Palette.ink)
                }
            }
            .rowPadding()
        }
    }

    private func bankDetails(of account: Account, bank: String?) -> String {
        let currency = account.currency == model.baseCurrency ? nil : account.currency
        let seen = model.balanceDates[account.id].map { RelativeTime.ago($0) }
        return [bank, account.type.label, currency, seen].compactMap(\.self).joined(
            separator: " · ")
    }

    /// An account I keep up to date: its balance, how fresh it is, and the action that
    /// refreshes it (count the cash, import a Satispay export).
    private func keptRow(_ account: Account) -> some View {
        HStack(spacing: Spacing.medium) {
            NavigationLink(value: AccountRoute(accountID: account.id)) {
                HStack(spacing: Spacing.medium) {
                    CategoryBadge(look: account.type.look)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title(of: account)).typeStyle(.strong).lineLimit(1)
                        Text(freshness(of: account, accounts: model, movements: movements))
                            .typeStyle(.caption).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            action(for: account)
        }
        .rowPadding()
    }

    /// "Contanti · 45,00 €"; cash nobody follows has no balance.
    private func title(of account: Account) -> String {
        guard !account.isUntrackedCash, let balance = model.balances[account.id] else {
            return account.displayName
        }
        let amount = balance.shown()
        return "\(account.displayName) · \(amount)"
    }

    /// Cash: "Conta" in blue, it is counted most. Meal vouchers: "Conta", quiet. Satispay:
    /// "Importa". Counting opens "Conta i contanti".
    @ViewBuilder
    private func action(for account: Account) -> some View {
        if account.type == .satispay {
            Button("Importa") { pickingFile = true }.buttonStyle(.ghost(.small))
        } else if account.isManual, !account.isUntrackedCash,
            account.type == .cash || account.type == .mealVouchers
        {
            let count = Button("Conta") { counting = account }
            if account.type == .cash {
                count.buttonStyle(.primary(.small))
            } else {
                count.buttonStyle(.ghost(.small))
            }
        }
    }

    /// "2 conti archiviati": tap to see them and bring one back.
    @ViewBuilder private var archived: some View {
        let archived = model.accounts.filter(\.isArchived)
        if !archived.isEmpty {
            Button {
                withAnimation(.snappy) { showingArchived.toggle() }
            } label: {
                Text(
                    archived.count == 1
                        ? "1 conto archiviato" : "\(archived.count) conti archiviati"
                )
                .typeStyle(.caption)
                .frame(maxWidth: .infinity)
                .padding(.vertical, Spacing.small)
                .contentShape(.rect)
            }
            if showingArchived {
                VStack(spacing: 0) {
                    ForEach(Array(archived.enumerated()), id: \.element.id) { index, account in
                        if index > 0 { Divider().overlay(Palette.hairline) }
                        HStack(spacing: Spacing.medium) {
                            Text(account.displayName).typeStyle(.strong)
                            Spacer()
                            Button("Ripristina") { model.setArchived(account, false) }
                                .buttonStyle(.ghost(.small))
                        }
                        .rowPadding()
                    }
                }
                .padding(.horizontal, Spacing.regular)
                .card(padding: 0)
            }
        }
    }
}

private struct NewAccountView: View {
    /// "USD · dollaro statunitense": the code, then its name in the device's language.
    static func currencyLabel(_ code: String) -> String {
        guard let name = Locale.current.localizedString(forCurrencyCode: code) else { return code }
        return "\(code) · \(name)"
    }

    let model: AccountsModel
    @State private var name = ""
    @State private var type = AccountType.mealVouchers
    @State private var currency: String
    @Environment(\.dismiss) private var dismiss

    init(model: AccountsModel) {
        self.model = model
        _currency = State(initialValue: model.baseCurrency)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Nome").typeStyle(.label)
                    TextField("es. Buoni Edenred", text: $name)
                        .font(AppFont.text(15))
                        .inputField(height: 44)
                }
                .card()
                VStack(spacing: 0) {
                    KeyValueRow("Tipo", divider: false) {
                        Menu {
                            ForEach(AccountType.manualChoices, id: \.self) { choice in
                                Button(choice.label) { type = choice }
                            }
                        } label: {
                            Chip(title: type.label, systemImage: type.look.symbol)
                        }
                        .buttonStyle(.plain)
                    }
                    KeyValueRow("Valuta") {
                        Menu {
                            ForEach(model.currencyChoices, id: \.self) { code in
                                Button(Self.currencyLabel(code)) { currency = code }
                            }
                        } label: {
                            Chip(title: currency, systemImage: "chevron.down")
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, Spacing.regular)
                .padding(.vertical, Spacing.tight)
                .card(padding: 0)
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.small)
        }
        .background(Palette.background)
        .safeAreaInset(edge: .bottom) {
            Button("Aggiungi") {
                model.create(name: name, type: type, currency: currency)
                dismiss()
            }
            .buttonStyle(.primary(.regular, fullWidth: true))
            .keyboardShortcut(.defaultAction)
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.small)
            .background(Palette.background)
        }
        .screenTitle("Nuovo conto")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
        }
    }
}

/// How fresh an account's balance is: "contati 12 giorni fa", "aggiornato 10 min fa",
/// "ultimo: ieri" for an import. Conti and the account detail say it the same way.
@MainActor
func freshness(of account: Account, accounts: AccountsModel, movements: MovementsModel)
    -> String
{
    if account.isUntrackedCash { return "il prelievo conta già come speso" }
    if account.feed == .csv {
        return movements.lastPaymentDay(on: [account.id])
            .map { "ultimo: \(RelativeTime.day($0))" } ?? "mai importato"
    }
    let counted = account.type == .cash || account.type == .mealVouchers
    guard let seen = accounts.balanceDates[account.id] else {
        return counted ? "mai contati" : "mai aggiornato"
    }
    return "\(counted ? "contati" : "aggiornato") \(RelativeTime.ago(seen))"
}

extension UTType {
    /// Excel's .xlsx, the format of Satispay's "Esporta movimenti".
    static let satispayExport = UTType("org.openxmlformats.spreadsheetml.sheet") ?? .spreadsheet
}
