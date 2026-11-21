import Observation
import SpiccioliAPI
import SpiccioliCore

/// State of the movements list: pages from the server, pull to refresh, errors.
@Observable @MainActor
final class MovementsModel {
    private(set) var movements: [RemoteMovement] = []
    private(set) var isLoading = false
    private(set) var hasLoaded = false
    var message: String?
    private var nextCursor: String?
    private let client: SpiccioliClient

    init(client: SpiccioliClient) {
        self.client = client
    }

    /// Movements grouped by payment day, newest day first.
    var days: [(day: CalendarDay, movements: [RemoteMovement])] {
        Dictionary(grouping: movements, by: \.date)
            .sorted { $0.key > $1.key }
            .map { (day: $0.key, movements: $0.value) }
    }

    var canLoadMore: Bool { nextCursor != nil }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let page = try await client.movements()
            movements = page.items
            nextCursor = page.nextCursor
            message = nil
        } catch {
            message = error.message
        }
        hasLoaded = true
    }

    func loadMore() async {
        guard let cursor = nextCursor, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let page = try await client.movements(cursor: cursor)
            movements += page.items
            nextCursor = page.nextCursor
        } catch {
            message = error.message
        }
    }

    /// Pull to refresh: ask the server to sync every active bank, then reload.
    func refresh() async {
        var notes: [String] = []
        do {
            for connection in try await client.connections() where connection.status == .active {
                let result = try await client.sync(connectionID: connection.id)
                if let note = result.note(for: connection.institution) { notes.append(note) }
            }
        } catch {
            notes.append(error.message)
        }
        await load()
        if !notes.isEmpty { message = notes.joined(separator: "\n") }
    }
}

extension SyncResult {
    /// Nil when the sync ran fine; otherwise why nothing new arrived.
    func note(for institution: String) -> String? {
        switch (outcome, block) {
        case (.success, _): nil
        case (.blocked, .dailyLimitReached): "\(institution): limite di 4 aggiornamenti al giorno."
        case (.blocked, .tooSoon): "\(institution): aggiornata da poco, riprova più tardi."
        case (.blocked, .consentExpired): "\(institution): permesso scaduto, rinnovalo."
        case (.blocked, nil): "\(institution): aggiornamento bloccato."
        case (.failed, _): "\(institution): aggiornamento fallito (\(error ?? "errore"))."
        }
    }
}
