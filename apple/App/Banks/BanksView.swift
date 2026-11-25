import SpiccioliAPI
import SwiftUI

struct BanksView: View {
    @State var model: BanksModel
    @State private var isChoosingBank = false
    @State private var connectionToDisconnect: BankConnection?
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            List {
                if let message = model.message {
                    Text(message).font(.footnote).foregroundStyle(.orange)
                }
                ForEach(model.connections) { connection in
                    Section {
                        ConnectionRow(connection: connection)
                        ForEach(model.accounts(of: connection)) { AccountRow(account: $0) }
                        Button("Aggiorna ora") { Task { await model.sync(connection) } }
                        // A pending connection has no consent yet: nothing to renew.
                        if connection.status != .pending, connection.consent != .active {
                            Button("Rinnova il permesso") {
                                Task {
                                    if let url = await model.renewalURL(for: connection) {
                                        openURL(url)
                                    }
                                }
                            }
                        }
                        Button("Scollega", role: .destructive) {
                            connectionToDisconnect = connection
                        }
                    }
                }
            }
            .overlay {
                if model.connections.isEmpty {
                    ContentUnavailableView(
                        "Nessuna banca", systemImage: "building.columns",
                        description: Text("Tocca + per collegarne una."))
                }
            }
            .confirmationDialog(
                "Scollegare \(connectionToDisconnect?.institution ?? "la banca")?",
                isPresented: Binding(
                    get: { connectionToDisconnect != nil },
                    set: { if !$0 { connectionToDisconnect = nil } }),
                titleVisibility: .visible,
                presenting: connectionToDisconnect
            ) { connection in
                Button("Scollega", role: .destructive) {
                    Task { await model.disconnect(connection) }
                }
            } message: { _ in
                Text("I movimenti già scaricati restano; l'app smette di aggiornarli.")
            }
            .navigationTitle("Banche")
            .toolbar {
                Button("Collega banca", systemImage: "plus") { isChoosingBank = true }
            }
            .sheet(isPresented: $isChoosingBank) {
                InstitutionPicker(model: model) { institution in
                    isChoosingBank = false
                    Task {
                        if let url = await model.authorizationURL(for: institution) {
                            openURL(url)
                        }
                    }
                }
            }
            .refreshable { await model.load() }
            .task { await model.load() }
            // Back from the bank's consent page in the browser: show the new connection.
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await model.load() } }
            }
        }
    }
}

private struct ConnectionRow: View {
    let connection: BankConnection

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(connection.institution).font(.headline)
            Text(status).font(.caption).foregroundStyle(.secondary)
            if let synced = connection.lastSyncedAt {
                Text("Aggiornata \(synced.formatted(.relative(presentation: .named)))")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var status: String {
        switch (connection.status, connection.consent) {
        case (.pending, _): "In attesa del consenso"
        case (_, .expired): "Permesso scaduto"
        case (_, .expiringSoon), (_, .active):
            "Permesso fino al "
                + (connection.expiresAt?.formatted(date: .abbreviated, time: .omitted) ?? "?")
        default: connection.status.rawValue
        }
    }
}

private struct AccountRow: View {
    let account: RemoteAccount

    var body: some View {
        HStack {
            Text(account.displayName)
            Spacer()
            if let balance = account.balances.first {
                Text(balance.amount.amount, format: .currency(code: balance.amount.currency))
                    .monospacedDigit()
            }
        }
    }
}

private struct InstitutionPicker: View {
    let model: BanksModel
    let choose: (BankInstitution) -> Void

    var body: some View {
        NavigationStack {
            List(model.institutions) { institution in
                Button(institution.name) { choose(institution) }
            }
            .navigationTitle("Scegli la banca")
            .task { await model.loadInstitutions() }
        }
    }
}
