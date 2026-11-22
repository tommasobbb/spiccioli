import Foundation
import SpiccioliStore

/// The device's copy of the user's data: a SQLite file in Application Support.
enum LocalData {
    /// The store in its file. If the file cannot be opened the app still runs on a store in
    /// memory, lost at quit, and says so with `problem`.
    static func open() -> (store: LocalStore, problem: String?) {
        do {
            let folder = try appFolder()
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

    /// Files shared with the app that the server does not have yet. Nil if the folder cannot be
    /// made: then a shared file cannot be imported, and the app says so.
    static func pendingUploads() -> PendingUploads? {
        try? PendingUploads(
            folder: appFolder().appending(path: "PendingUploads", directoryHint: .isDirectory))
    }

    /// iOS puts a copy of a file opened from some apps (AirDrop, Mail) in Documents/Inbox: once
    /// the file waits in PendingUploads, that copy is no longer needed.
    static func removeInboxCopy(_ url: URL) {
        guard
            let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)
                .first,
            url.standardizedFileURL.path.hasPrefix(documents.appending(path: "Inbox").path)
        else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// Application Support/Spiccioli.
    private static func appFolder() throws -> URL {
        let folder = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil,
            create: true
        ).appending(path: "Spiccioli", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}
