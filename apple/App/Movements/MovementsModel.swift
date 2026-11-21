import Foundation
import Observation
import SpiccioliAPI
import SpiccioliCore
import SpiccioliStore

/// State of the movements screens: the movements as the local store has them (with this
/// device's pending edits on top), editing them offline, and syncing with the server.
@Observable @MainActor
final class MovementsModel {
    private(set) var blocks: [MovementBlock] = []
    /// Edits made on this device that the server does not have yet.
    private(set) var pendingEdits = 0
    private(set) var hasLoaded = false
    var message: String?
    private let store: LocalStore
    private let engine: SyncEngine
    private let client: SpiccioliClient

    init(store: LocalStore, engine: SyncEngine, client: SpiccioliClient, message: String? = nil) {
        self.store = store
        self.engine = engine
        self.client = client
        self.message = message
    }

    /// Movements grouped by payment day, newest day first (the store keeps them in that order).
    var days: [(day: CalendarDay, blocks: [MovementBlock])] {
        Dictionary(grouping: blocks, by: \.movement.date)
            .sorted { $0.key > $1.key }
            .map { (day: $0.key, blocks: $0.value) }
    }

    func block(id: UUID) -> MovementBlock? {
        blocks.first { $0.id == id }
    }

    /// Follows the store: every pull and every edit shows at once. Runs while the view is on
    /// screen (SwiftUI cancels it when the view goes away).
    func observe() async {
        do {
            for try await blocks in store.movementBlockUpdates() {
                self.blocks = blocks
                pendingEdits = (try? store.pendingEditCount()) ?? 0
                hasLoaded = true
            }
        } catch is CancellationError {
            return
        } catch {
            message = "Lettura dell'archivio locale non riuscita."
        }
    }

    /// Sends this device's edits and downloads what changed on the server.
    func syncNow() async {
        if let note = await syncNote() { message = note }
    }

    /// Pull to refresh: ask the server to sync every active bank, then sync this device.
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
        if let note = await syncNote(), !notes.contains(note) { notes.append(note) }
        message = notes.isEmpty ? nil : notes.joined(separator: "\n")
    }

    /// Empty or blank = no title (the counterparty shows instead).
    func setTitle(_ title: String, for id: UUID) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let newTitle = trimmed.isEmpty ? nil : trimmed
        guard let current = block(id: id), newTitle != current.movement.title else { return }
        edit { try store.setTitle(newTitle, movementID: id) }
    }

    func markSeen(_ id: UUID) {
        edit { try store.setReview(.seen, movementID: id) }
    }

    /// Saves the edit locally (the screen updates at once), then tries to send it. Offline it
    /// simply waits: the next sync sends it.
    private func edit(_ change: () throws -> Void) {
        do {
            try change()
        } catch {
            message = "Modifica non salvata."
            return
        }
        Task {
            if let note = await syncNote(reportingUnreachable: false) { message = note }
        }
    }

    /// Nil when the sync went fine and nothing was dropped.
    private func syncNote(reportingUnreachable: Bool = true) async -> String? {
        do {
            let report = try await engine.sync()
            return switch report.dropped {
            case 0: nil
            case 1: "1 modifica scartata: era cambiata su un altro dispositivo."
            case let dropped:
                "\(dropped) modifiche scartate: erano cambiate su un altro dispositivo."
            }
        } catch APIError.unreachable where !reportingUnreachable {
            return nil
        } catch {
            return syncMessage(for: error)
        }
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
