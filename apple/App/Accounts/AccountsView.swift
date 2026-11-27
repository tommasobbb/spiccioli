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
    let imports: SatispayImports
    @State private var adding = false
    @State private var pickingFile = false
    @State private var showingArchived = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let message = model.message {
                    Text(message).typeStyle(.caption)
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
        .navigationDestination(for: AccountRoute.self) { route in
            AccountDetailView(model: model, id: route.accountID)
        }
        .toolbar {
            Button("Nuovo conto", systemImage: "plus") { adding = true }
        }
        .sheet(isPresented: $adding) {
            NavigationStack { NewAccountView(model: model) }
        }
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

    /// A bank's account: its bank, its type and when the bank last told its balance.
    private func bankRow(_ account: Account) -> some View {
        let bank = banks.institution(of: account.connectionID) ?? account.displayName
        let seen = model.balanceDates[account.id].map { " · \(RelativeTime.ago($0))" } ?? ""
        return NavigationLink(value: AccountRoute(accountID: account.id)) {
            HStack(spacing: Spacing.medium) {
                BankMark(name: bank)
                VStack(alignment: .leading, spacing: 2) {
                    Text(bank).typeStyle(.strong)
                    Text(account.type.label + seen).typeStyle(.caption).lineLimit(1)
                }
                Spacer(minLength: Spacing.small)
                if let balance = model.balances[account.id] {
                    MoneyText(money: balance).fontWeight(.bold).foregroundStyle(Palette.ink)
                }
            }
            .rowPadding()
        }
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
                        Text(freshness(of: account)).typeStyle(.caption).lineLimit(1)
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
        let amount = balance.amount.formatted(.currency(code: balance.currency))
        return "\(account.displayName) · \(amount)"
    }

    private func freshness(of account: Account) -> String {
        if account.isUntrackedCash { return "il prelievo conta già come speso" }
        if account.feed == .csv {
            return movements.lastPaymentDay(on: [account.id])
                .map { "ultimo: \(RelativeTime.day($0))" } ?? "mai importato"
        }
        let counted = account.type == .cash || account.type == .mealVouchers
        guard let seen = model.balanceDates[account.id] else {
            return counted ? "mai contati" : "mai aggiornato"
        }
        return "\(counted ? "contati" : "aggiornato") \(RelativeTime.ago(seen))"
    }

    /// Cash: "Conta" in blue, it is counted most. Meal vouchers: "Conta", quiet. Satispay:
    /// "Importa". Counting opens the account, where the count is.
    @ViewBuilder
    private func action(for account: Account) -> some View {
        if account.type == .satispay {
            Button("Importa") { pickingFile = true }.buttonStyle(.ghost(.small))
        } else if account.isManual, !account.isUntrackedCash,
            account.type == .cash || account.type == .mealVouchers
        {
            let link = NavigationLink("Conta", value: AccountRoute(accountID: account.id))
            if account.type == .cash {
                link.buttonStyle(.primary(.small))
            } else {
                link.buttonStyle(.ghost(.small))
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

extension View {
    /// A row inside a list card: 12 pt above and below (the card gives the 16 pt sides).
    fileprivate func rowPadding() -> some View {
        padding(.vertical, Spacing.medium)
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
        Form {
            TextField("Nome (es. Buoni Edenred)", text: $name)
            Picker("Tipo", selection: $type) {
                ForEach(AccountType.manualChoices, id: \.self) { Text($0.label).tag($0) }
            }
            Picker("Valuta", selection: $currency) {
                ForEach(model.currencyChoices, id: \.self) { code in
                    Text(Self.currencyLabel(code)).tag(code)
                }
            }
        }
        .navigationTitle("Nuovo conto")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Aggiungi") {
                    model.create(name: name, type: type, currency: currency)
                    dismiss()
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }
}

/// One account: its balance and, for a manual one, rename, archive and count.
struct AccountDetailView: View {
    let model: AccountsModel
    let id: UUID
    @State private var name = ""
    @State private var counted = ""

    var body: some View {
        if let account = model.account(id: id) {
            form(for: account)
        } else {
            ContentUnavailableView("Conto non più disponibile", systemImage: "wallet.bifold")
        }
    }

    private func form(for account: Account) -> some View {
        Form {
            if let message = model.message {
                Text(message).font(.footnote).foregroundStyle(.orange)
            }
            Section {
                LabeledContent("Tipo", value: account.type.label)
                if account.isUntrackedCash {
                    // No balance: nobody writes down what is spent from it.
                } else if let balance = model.balances[account.id] {
                    LabeledContent("Saldo") {
                        Text(balance.amount, format: .currency(code: balance.currency))
                            .monospacedDigit()
                    }
                } else {
                    LabeledContent("Saldo", value: "Non ancora noto")
                }
            }
            if account.isManual {
                Section("Nome") {
                    TextField(account.displayName, text: $name)
                        .onSubmit { model.rename(account, to: name) }
                }
                if account.type == .cash {
                    Section {
                        Toggle(
                            "Seguo i contanti",
                            isOn: Binding(
                                get: { account.isTracked },
                                set: { model.setTracked(account, $0) }))
                    } footer: {
                        Text(
                            account.isTracked
                                ? "Segni le spese in contanti o li conti ogni tanto."
                                : "Quello che prelevi conta come speso il giorno del prelievo. "
                                    + "Le spese segnate qui non contano nel Riepilogo; "
                                    + "rimborsi ed entrate sì.")
                    }
                }
                if !account.isUntrackedCash {
                    countSection(for: account)
                }
                Section {
                    Button(account.isArchived ? "Ripristina" : "Archivia") {
                        model.setArchived(account, !account.isArchived)
                    }
                } footer: {
                    Text("Archiviato non compare più tra i conti, ma i suoi movimenti restano.")
                }
            }
        }
        .navigationTitle(account.displayName)
        .onAppear { name = account.displayName }
        .onDisappear { if account.isManual { model.rename(account, to: name) } }
    }

    private func countSection(for account: Account) -> some View {
        Section {
            TextField("Quanto hai adesso?", text: $counted)
                #if os(iOS)
                    .keyboardType(.decimalPad)
                #endif
            Button("Conta") {
                if model.countCash(account, counted: counted) { counted = "" }
            }
            .disabled(counted.isEmpty)
        } header: {
            Text("Conta")
        } footer: {
            Text(
                "Quello che conti diventa il saldo; la differenza da quanto si aspettava "
                    + "l'app diventa un movimento (una spesa, se ne hai meno).")
        }
    }
}

extension UTType {
    /// Excel's .xlsx, the format of Satispay's "Esporta movimenti".
    static let satispayExport = UTType("org.openxmlformats.spreadsheetml.sheet") ?? .spreadsheet
}
