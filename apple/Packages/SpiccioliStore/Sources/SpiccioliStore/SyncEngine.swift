import Foundation
import SpiccioliCore

/// The server, as the sync needs it: `GET` and `POST /v1/changes`.
///
/// A protocol so the store does not know about HTTP: the app makes `SpiccioliClient` conform,
/// tests use a fake server in memory.
public protocol ChangesRemote: Sendable {
    /// The rows changed after version `since`, at most about `limit` (a version is never split).
    func changes(since: Int64, limit: Int) async throws -> ChangePage
    /// This device's edits, in order. One result per edit.
    func push(_ mutations: [Mutation]) async throws -> [MutationResult]
}

/// What one sync did with this device's edits.
public struct SyncReport: Hashable, Sendable {
    /// Edits the server took.
    public var applied = 0
    /// Edits the server refused because another device changed the same thing first: the
    /// server's value shows again.
    public var conflicts = 0
    /// Edits the server refused because they can never apply (the thing is gone, the edit makes
    /// no sense): the server's value shows again.
    public var rejected = 0

    /// Every edit the server refused.
    public var dropped: Int { conflicts + rejected }

    public init(applied: Int = 0, conflicts: Int = 0, rejected: Int = 0) {
        self.applied = applied
        self.conflicts = conflicts
        self.rejected = rejected
    }

    mutating func add(_ other: SyncReport) {
        applied += other.applied
        conflicts += other.conflicts
        rejected += other.rejected
    }
}

public enum SyncError: Error, Equatable, Sendable {
    /// The server said there is more but did not move past `since`: stop instead of looping.
    case serverDidNotAdvance(since: Int64)
}

/// Brings this device and the server level: first it sends the edits waiting in the outbox,
/// then it downloads what changed since the last sync, page by page.
///
/// Safe to stop at any point: every page is stored with its version in one transaction, and
/// every edit is "set this value", so the next sync resumes where this one stopped.
public actor SyncEngine {
    /// The most edits `POST /v1/changes` takes at once.
    static let pushBatchSize = 500

    private let store: LocalStore
    private let remote: any ChangesRemote
    private let pageSize: Int
    /// The sync in progress: a second caller waits for it instead of starting another.
    private var running: Task<SyncReport, any Error>?

    public init(store: LocalStore, remote: any ChangesRemote, pageSize: Int = 500) {
        self.store = store
        self.remote = remote
        self.pageSize = pageSize
    }

    /// Runs one sync, or joins the one already running. Throws if the server cannot be reached:
    /// nothing is lost, edits stay in the outbox.
    @discardableResult
    public func sync() async throws -> SyncReport {
        if let running { return try await running.value }
        let task = Task {
            defer { running = nil }
            return try await run()
        }
        running = task
        return try await task.value
    }

    /// Push, pull, then run the automatisms over what arrived (merging typed movements with the
    /// bank's rows, then the rules): what they change goes out at once, so the other devices
    /// see movements already merged and classified.
    private func run() async throws -> SyncReport {
        var report = try await pushPending()
        try await pullChanges()
        if try store.applyAutomations() > 0 {
            let second = try await pushPending()
            report.add(second)
        }
        return report
    }

    private func pushPending() async throws -> SyncReport {
        var report = SyncReport()
        let pending = try store.pendingMutations()
        for start in stride(from: 0, to: pending.count, by: Self.pushBatchSize) {
            let batch = Array(pending[start..<min(start + Self.pushBatchSize, pending.count)])
            let results = try await remote.push(batch)
            try store.acknowledge(pushed: batch, results: results)
            for result in results {
                switch result.outcome {
                case .applied: report.applied += 1
                case .conflict: report.conflicts += 1
                case .rejected: report.rejected += 1
                }
            }
        }
        return report
    }

    private func pullChanges() async throws {
        var since = try store.lastVersion()
        while true {
            let page = try await remote.changes(since: since, limit: pageSize)
            try store.apply(page)
            guard page.hasMore else { return }
            guard page.until > since else { throw SyncError.serverDidNotAdvance(since: since) }
            since = page.until
        }
    }
}
