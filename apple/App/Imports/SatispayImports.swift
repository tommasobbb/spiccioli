import Foundation
import SpiccioliAPI
import SpiccioliStore

/// Satispay exports shared with the app: "Apri in…" / "Condividi" from another app, or picked
/// with "Importa da Satispay" in Conti. A file first waits on disk (PendingUploads), so nothing
/// is lost offline; it goes up at once when the server answers, otherwise the next time the app
/// opens or comes back to the foreground. The server makes the movements; a device sync brings
/// them here.
@MainActor
@Observable
final class SatispayImports {
    /// What the last attempt did: a toast when it all went well, an alert when something went
    /// wrong. Nil when there is nothing to say.
    var outcome: ImportOutcome?
    private let client: SpiccioliClient
    private let engine: SyncEngine
    private let uploads: PendingUploads?
    private var uploading = false

    init(client: SpiccioliClient, engine: SyncEngine, uploads: PendingUploads?) {
        self.client = client
        self.engine = engine
        self.uploads = uploads
    }

    /// A file opened from another app or picked in the file importer.
    func receive(_ url: URL) async {
        guard let uploads else {
            outcome = ImportOutcome(
                imported: [],
                problems: ["Cartella dei file in attesa non disponibile: import non possibile."])
            return
        }
        // Files outside the app's own folders are readable only inside this access.
        let scoped = url.startAccessingSecurityScopedResource()
        var readable = true
        do {
            try uploads.add(try Data(contentsOf: url))
        } catch {
            readable = false
            outcome = ImportOutcome(imported: [], problems: ["File non leggibile."])
        }
        if scoped { url.stopAccessingSecurityScopedResource() }
        LocalData.removeInboxCopy(url)
        if readable { await uploadPending(reportingOffline: true) }
    }

    /// Sends the waiting files, oldest first, then syncs to bring their movements here.
    /// `reportingOffline`: say so when the server cannot be reached (a file the user just shared).
    func uploadPending(reportingOffline: Bool = false) async {
        guard let uploads, !uploading else { return }
        uploading = true
        defer { uploading = false }
        var sent: [ImportSummary] = []
        var problems: [String] = []
        do {
            let report = try await uploads.deliver { data in
                do throws(APIError) {
                    sent.append(try await client.importSatispay(data))
                    return .delivered
                } catch let error where error.isWorthRetrying {
                    if reportingOffline {
                        problems.append(
                            "\(error.message)\nIl file è salvato: partirà alla prossima apertura.")
                    }
                    return .later
                } catch {
                    problems.append(refusalMessage(error))
                    return .refused
                }
            }
            if report.delivered > 0, let syncProblem = await syncNote(engine) {
                problems.append(syncProblem)
            }
        } catch {
            problems.append("File in attesa non leggibili.")
        }
        if !sent.isEmpty || !problems.isEmpty {
            outcome = ImportOutcome(imported: sent.map(importMessage), problems: problems)
        }
    }
}

/// What one import did: a line per file that went up, a line per problem.
struct ImportOutcome: Equatable {
    let id = UUID()
    let imported: [String]
    let problems: [String]

    var hasProblems: Bool { !problems.isEmpty }
    /// Every line, for the alert or the week review.
    var text: String { (imported + problems).joined(separator: "\n") }
}

/// "Satispay: 11 movimenti nuovi, 1 aggiornato. 2 righe saltate."
func importMessage(_ summary: ImportSummary) -> String {
    var parts = [count(summary.new, "movimento nuovo", "movimenti nuovi")]
    if summary.updated > 0 { parts.append(count(summary.updated, "aggiornato", "aggiornati")) }
    if summary.removed > 0 { parts.append(count(summary.removed, "tolto", "tolti")) }
    var message = "Satispay: " + parts.joined(separator: ", ") + "."
    if summary.skipped > 0 {
        message += " " + count(summary.skipped, "riga saltata", "righe saltate") + "."
    }
    return message
}

private func count(_ value: Int, _ one: String, _ many: String) -> String {
    "\(value) \(value == 1 ? one : many)"
}

private func refusalMessage(_ error: APIError) -> String {
    switch error {
    case .server(_, "unsupported_file"): "Questo file non è un export di Satispay (.xlsx)."
    case .server(_, "file_too_large"): "File troppo grande per un export di Satispay."
    default: error.message
    }
}
