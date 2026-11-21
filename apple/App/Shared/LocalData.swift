import Foundation
import SpiccioliStore

/// The device's copy of the user's data: a SQLite file in Application Support.
enum LocalData {
    /// The store in its file. If the file cannot be opened the app still runs on a store in
    /// memory, lost at quit, and says so with `problem`.
    static func open() -> (store: LocalStore, problem: String?) {
        do {
            let folder = try FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil,
                create: true
            ).appending(path: "Spiccioli", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            return (
                try LocalStore(
                    path: folder.appending(path: "store.sqlite").path(percentEncoded: false)), nil
            )
        } catch {
            do {
                return (
                    try LocalStore.inMemory(),
                    "Archivio locale non disponibile: le modifiche si perdono alla chiusura."
                )
            } catch {
                fatalError("SQLite in memory is not available: \(error)")
            }
        }
    }
}
