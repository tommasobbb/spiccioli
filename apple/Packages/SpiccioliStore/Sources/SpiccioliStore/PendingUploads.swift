import Foundation

/// Files shared with the app that the server has not received yet: Satispay exports picked while
/// offline. Like the outbox, but for whole files (too big for a row, sent to another endpoint):
/// each waits in `folder` and goes up oldest first, at the next chance.
public struct PendingUploads: Sendable {
    /// What became of one file the app tried to send.
    public enum Delivery: Sendable {
        /// The server has it: forget the file.
        case delivered
        /// The server will never take it (e.g. not a Satispay export): forget the file too.
        case refused
        /// Not now (offline, server failing): keep it and the ones after it for next time.
        case later
    }

    public struct Report: Equatable, Sendable {
        public var delivered = 0
        public var refused = 0
        public var waiting = 0
    }

    public let folder: URL

    public init(folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        self.folder = folder
    }

    /// Keeps a copy of `data` until it is delivered.
    @discardableResult
    public func add(_ data: Data, now: Date = .now) throws -> URL {
        // Milliseconds first, zero-padded: the name sorts in arrival order.
        let stamp = String(format: "%015.0f", (now.timeIntervalSince1970 * 1000).rounded())
        let file = folder.appending(path: "\(stamp)-\(UUID().uuidString).xlsx")
        try data.write(to: file, options: .atomic)
        return file
    }

    /// Forgets every waiting file: they were shared by a user who is no longer signed in.
    public func discardAll() throws {
        for file in try waiting() {
            try FileManager.default.removeItem(at: file)
        }
    }

    /// The waiting files, oldest first.
    public func waiting() throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "xlsx" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Tries every waiting file in order with `send`. Stops at the first `.later`: the files after
    /// it wait too, so they still go up in order. `isolation` lets `send` run on the caller's
    /// actor (the app's main actor) without being `Sendable`.
    public func deliver(
        isolation: isolated (any Actor)? = #isolation,
        _ send: (Data) async -> Delivery
    ) async throws -> Report {
        var report = Report()
        let files = try waiting()
        for (index, file) in files.enumerated() {
            switch await send(try Data(contentsOf: file)) {
            case .delivered:
                report.delivered += 1
            case .refused:
                report.refused += 1
            case .later:
                report.waiting = files.count - index
                return report
            }
            try FileManager.default.removeItem(at: file)
        }
        return report
    }
}
