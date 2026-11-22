import SpiccioliAPI
import SpiccioliStore

extension APIError {
    /// A short Italian sentence for the development screens.
    var message: String {
        switch self {
        case .unreachable:
            "Server non raggiungibile. È acceso? (make api)"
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
@MainActor
func syncNote(_ engine: SyncEngine, reportingUnreachable: Bool = true) async -> String? {
    do {
        let report = try await engine.sync()
        return switch report.dropped {
        case 0: nil
        case 1: "1 modifica scartata: era cambiata su un altro dispositivo."
        case let dropped: "\(dropped) modifiche scartate: erano cambiate su un altro dispositivo."
        }
    } catch APIError.unreachable where !reportingUnreachable {
        return nil
    } catch {
        return syncMessage(for: error)
    }
}
