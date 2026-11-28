import SpiccioliAPI
import SwiftUI

/// Linked banks, opened from Tu: link, refresh, renew the permission, disconnect. A bank whose
/// permission runs out comes first, in an attention card that says what happens and how to fix
/// it; the banks that work are calm.
struct BanksView: View {
    let model: BanksModel
    @State private var isChoosingBank = false
    @State private var connectionToDisconnect: BankConnection?
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let message = model.message { Banner(problem: message) }
                if model.connections.isEmpty {
                    EmptyState(
                        title: "Nessuna banca",
                        text: "Collegane una: i movimenti arrivano da soli."
                    ) {
                        Button("Collega una banca") { isChoosingBank = true }
                            .buttonStyle(.primary)
                    }
                } else {
                    let toRenew = model.toRenew
                    ForEach(toRenew) { RenewCard(model: model, connection: $0, disconnect: ask) }
                    ForEach(model.connections.filter { !toRenew.contains($0) }) { connection in
                        ConnectionCard(model: model, connection: connection, disconnect: ask)
                    }
                    Button("Collega un'altra banca", systemImage: "plus") { isChoosingBank = true }
                        .buttonStyle(.dashed)
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.small)
        }
        .background(Palette.background)
        .screenTitle("Banche")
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

    private func ask(_ connection: BankConnection) {
        connectionToDisconnect = connection
    }
}

/// A bank whose permission runs out or ran out: what happens, and the button that renews it.
private struct RenewCard: View {
    let model: BanksModel
    let connection: BankConnection
    let disconnect: (BankConnection) -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            HStack(spacing: Spacing.medium) {
                BankMark(name: connection.institution)
                VStack(alignment: .leading, spacing: 2) {
                    Text(connection.institution).typeStyle(.cardTitle)
                    Text(headline).font(AppFont.text(13, weight: .semibold, relativeTo: .caption))
                }
                Spacer(minLength: 0)
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(Palette.attention)
            }
            Text(consequence).typeStyle(.body)
            Button("Rinnova il permesso") {
                Task {
                    if let url = await model.renewalURL(for: connection) { openURL(url) }
                }
            }
            .buttonStyle(.primary(.regular, fullWidth: true))
            Button {
                disconnect(connection)
            } label: {
                DisconnectLabel()
            }
            .buttonStyle(.ghost(.small))
            .frame(maxWidth: .infinity)
        }
        .card(.attention)
    }

    private var expired: Bool { connection.consent == .expired }

    /// "Il permesso scade tra 5 giorni", "Il permesso scade oggi", "Permesso scaduto".
    private var headline: String {
        guard !expired, let end = connection.expiresAt else { return "Permesso scaduto" }
        let calendar = Calendar.current
        let days =
            calendar.dateComponents(
                [.day], from: calendar.startOfDay(for: Date()), to: calendar.startOfDay(for: end)
            ).day ?? 0
        switch days {
        case ...0: return "Il permesso scade oggi"
        case 1: return "Il permesso scade domani"
        default: return "Il permesso scade tra \(days) giorni"
        }
    }

    private var consequence: String {
        let bank = connection.institution
        let renew = "Rinnovarlo richiede un minuto nell'app della banca."
        if expired {
            return "I movimenti di \(bank) non arrivano più. \(renew)"
        }
        let day = connection.expiresAt.map { "Dopo il \(longDate($0))" } ?? "Presto"
        return "\(day) i movimenti di \(bank) smettono di arrivare. \(renew)"
    }
}

/// A bank that works: when it last spoke, until when it may, its accounts, refresh and
/// disconnect.
private struct ConnectionCard: View {
    let model: BanksModel
    let connection: BankConnection
    let disconnect: (BankConnection) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Spacing.medium) {
                BankMark(name: connection.institution)
                VStack(alignment: .leading, spacing: 2) {
                    Text(connection.institution).typeStyle(.cardTitle)
                    HStack(spacing: 6) {
                        if connection.status != .pending {
                            Circle().fill(Palette.positive).frame(width: 9, height: 9)
                        }
                        Text(status).typeStyle(.caption).lineLimit(1)
                    }
                }
            }
            .padding(.bottom, Spacing.small)
            if let end = connection.expiresAt {
                KeyValueRow("Permesso fino al") { Text(longDate(end)) }
            }
            ForEach(model.accounts(of: connection)) { account in
                KeyValueRow(account.displayName) {
                    if let balance = account.balances.first {
                        MoneyText(money: balance.amount)
                    }
                }
            }
            HStack(spacing: Spacing.small) {
                Button("Aggiorna ora", systemImage: "arrow.clockwise") {
                    Task { await model.sync(connection) }
                }
                .buttonStyle(.ghost(.small, fullWidth: true))
                Button {
                    disconnect(connection)
                } label: {
                    DisconnectLabel()
                }
                .buttonStyle(.ghost(.small, fullWidth: true))
            }
            .padding(.top, Spacing.medium)
        }
        .card()
    }

    /// "Collegata · aggiornata 10 min fa", or what it still waits for.
    private var status: String {
        if connection.status == .pending { return "In attesa del consenso" }
        guard let synced = connection.lastSyncedAt else { return "Collegata · mai aggiornata" }
        return "Collegata · aggiornata \(RelativeTime.ago(synced))"
    }
}

/// "Scollega" in the destructive colour (the Text's own colour wins over the button's ink).
private struct DisconnectLabel: View {
    var body: some View {
        Text("Scollega").foregroundStyle(Palette.destructive)
    }
}

/// "12 marzo 2027".
private func longDate(_ date: Date) -> String {
    date.formatted(.dateTime.day().month(.wide).year())
}

private struct InstitutionPicker: View {
    let model: BanksModel
    let choose: (BankInstitution) -> Void
    @State private var search = ""

    var body: some View {
        let shown = model.institutions(matching: search)
        NavigationStack {
            List {
                if shown.isEmpty && !model.institutions.isEmpty {
                    Text("Nessuna banca con questo nome.")
                        .typeStyle(.body)
                        .foregroundStyle(Palette.muted)
                        .frame(maxWidth: .infinity)
                        .padding(.top, Spacing.large)
                        .bareRow()
                }
                ForEach(shown) { institution in
                    Button {
                        choose(institution)
                    } label: {
                        HStack(spacing: Spacing.medium) {
                            BankMark(name: institution.name)
                            Text(institution.name).typeStyle(.strong).foregroundStyle(Palette.ink)
                            Spacer(minLength: 0)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .designRow()
                }
            }
            .designList()
            // Above the list, not in it: the field stays put while the banks scroll under it.
            .safeAreaInset(edge: .top) {
                SearchField(prompt: "Cerca la tua banca", text: $search)
                    .padding(.horizontal, Spacing.regular)
                    .padding(.vertical, Spacing.small)
                    .background(Palette.background)
            }
            .screenTitle("Scegli la banca")
            .task { await model.loadInstitutions() }
        }
    }
}
