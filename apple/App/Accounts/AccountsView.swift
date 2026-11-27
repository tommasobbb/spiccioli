import SpiccioliCore
import SwiftUI
import UniformTypeIdentifiers

/// An account of the list to open (a typed value: the Tu stack also opens movements by UUID).
struct AccountRoute: Hashable {
    let accountID: UUID
}

/// Every account with its balance. Manual ones (cash, meal vouchers...) are created and edited
/// here; banks are linked from the Banche tab, Satispay exports imported from here. "Esci" sits at
/// the bottom until there is a settings screen.
struct AccountsView: View {
    let model: AccountsModel
    let imports: SatispayImports
    let auth: AuthModel
    @State private var adding = false
    @State private var pickingFile = false
    @State private var signingOut = false

    var body: some View {
        NavigationStack {
            List {
                if let message = model.message {
                    Text(message).font(.footnote).foregroundStyle(.orange)
                }
                section("Banche e file", model.active.filter { !$0.isManual })
                section("A mano", model.active.filter(\.isManual))
                let archived = model.accounts.filter(\.isArchived)
                if !archived.isEmpty {
                    Section("Archiviati") {
                        ForEach(archived) { account in
                            HStack {
                                Text(account.displayName).foregroundStyle(.secondary)
                                Spacer()
                                Button("Ripristina") { model.setArchived(account, false) }
                            }
                        }
                    }
                }
                #if DEBUG
                    Section {
                        NavigationLink("Design system") { DesignGallery() }
                    }
                #endif
                Section {
                    Button("Esci", role: .destructive) { signingOut = true }
                }
            }
            .navigationTitle("Conti")
            .confirmationDialog("Uscire da questo dispositivo?", isPresented: $signingOut) {
                Button("Esci", role: .destructive) { Task { await auth.signOut() } }
            } message: {
                Text(
                    "Il codice smette di funzionare: per rientrare ne serve uno nuovo. I dati restano."
                )
            }
            .navigationDestination(for: AccountRoute.self) { route in
                AccountDetailView(model: model, id: route.accountID)
            }
            .toolbar {
                Button("Importa da Satispay", systemImage: "square.and.arrow.down") {
                    pickingFile = true
                }
                Button("Nuovo conto", systemImage: "plus") { adding = true }
            }
            .sheet(isPresented: $adding) {
                NavigationStack { NewAccountView(model: model) }
            }
            .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.satispayExport]) {
                if case .success(let url) = $0 { Task { await imports.receive(url) } }
            }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ accounts: [Account]) -> some View {
        if !accounts.isEmpty {
            Section(title) {
                ForEach(accounts) { account in
                    NavigationLink(value: AccountRoute(accountID: account.id)) {
                        HStack {
                            Text(account.displayName)
                            Spacer()
                            if !account.isUntrackedCash, let balance = model.balances[account.id] {
                                Text(balance.amount, format: .currency(code: balance.currency))
                                    .monospacedDigit()
                            }
                        }
                    }
                }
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
