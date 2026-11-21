import SpiccioliAPI
import SpiccioliStore

extension APIError {
    /// A short Italian sentence for the development screens.
    var message: String {
        switch self {
        case .unreachable:
            "Server non raggiungibile. È acceso? (make api)"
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
