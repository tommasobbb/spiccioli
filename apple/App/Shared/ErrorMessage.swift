import SpiccioliAPI
import SpiccioliCore
import SpiccioliStore

extension APIError {
    /// What went wrong, as a short Italian sentence.
    var message: String {
        switch self {
        case .unreachable:
            "Il server non risponde. Controlla la connessione e riprova."
        case .cancelled:
            "Richiesta annullata."
        case .server(401, _):
            "Il server non accetta più il codice di accesso."
        case .server(429, _):
            "La banca ha raggiunto il limite di accessi: riprova più tardi."
        case .server(let status, let code):
            "Errore del server \(status)\(code.map { " (\($0))" } ?? "")."
        case .invalidResponse(let detail):
            "Risposta non valida: \(detail)."
        }
    }
}

/// Why a device sync failed, as a short Italian sentence.
func syncMessage(for error: any Error) -> String {
    switch error {
    case let error as APIError: error.message
    case SyncError.serverDidNotAdvance: "Sincronizzazione interrotta: il server non va avanti."
    default: "Sincronizzazione non riuscita."
    }
}

/// Syncs this device. Nil when it went fine and nothing was dropped; otherwise a note to show.
/// Right after an edit, pass `reportingUnreachable: false`: offline the edit simply waits.
/// A refused code is no note either: the app is already back to the sign-in screen, which says
/// so, and a note kept by a model would still be there after a new code is pasted.
@MainActor
func syncNote(_ engine: SyncEngine, reportingUnreachable: Bool = true) async -> String? {
    do {
        let report = try await engine.sync()
        return droppedNote(report)
    } catch APIError.unreachable where !reportingUnreachable {
        return nil
    } catch APIError.cancelled {
        return nil
    } catch let error as APIError where error.isUnauthorized {
        return nil
    } catch {
        return syncMessage(for: error)
    }
}

/// Syncs this device: the problems it met, none when it went fine and nothing was dropped, nor
/// when the server refused the code (the sign-in screen says it, see `syncNote`).
@MainActor
func syncProblems(_ engine: SyncEngine) async -> [SyncProblem] {
    do {
        let report = try await engine.sync()
        return droppedNote(report).map { [.other($0)] } ?? []
    } catch APIError.unreachable {
        return [.offline]
    } catch APIError.cancelled {
        return []
    } catch let error as APIError where error.isUnauthorized {
        return []
    } catch {
        return [.other(syncMessage(for: error))]
    }
}

/// What a bank's server-side sync met, if anything went wrong.
func syncProblem(for error: any Error) -> SyncProblem {
    if case APIError.unreachable = error { return .offline }
    return .other(syncMessage(for: error))
}

/// What the server refused, if anything: edits changed first on another device, or edits it
/// could never take. Either way the server's value shows again.
private func droppedNote(_ report: SyncReport) -> String? {
    switch (report.conflicts, report.rejected) {
    case (0, 0): nil
    case (1, 0): "1 modifica scartata: era cambiata su un altro dispositivo."
    case (let conflicts, 0):
        "\(conflicts) modifiche scartate: erano cambiate su un altro dispositivo."
    case (_, _) where report.dropped == 1: "1 modifica non salvata: il server non l'ha accettata."
    default: "\(report.dropped) modifiche non salvate: il server non le ha accettate."
    }
}
