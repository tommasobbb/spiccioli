// What to tell the user after a sync: one notice per kind of trouble, not one line per error
// ("Avvisi e stati": what happens, what it means, what to do). Pure: the app turns each notice
// into a banner with its own words. A bank that only refused for now is not a banner: nothing is
// wrong, so the app says it once in a toast that leaves by itself.

/// Something that went wrong while syncing this device or a bank.
public enum SyncProblem: Hashable, Sendable {
    /// The server cannot be reached: no network, or the server is down.
    case offline
    /// The bank did not answer; the server tries again on its own.
    case bankNotAnswering(institution: String)
    /// The bank's permission ran out: only the user can renew it.
    case consentExpired(institution: String)
    /// The bank's permission runs out soon: it still works, but only the user can renew it.
    case consentExpiring(institution: String)
    /// The bank refused for now (daily limit, synced a moment ago): nothing to do.
    case bankBlocked(institution: String, reason: String)
    /// Anything else, already in words.
    case other(String)
}

/// A bank that refused for now, with why ("limite di 4 aggiornamenti al giorno").
public struct BlockedBank: Hashable, Sendable {
    public let institution: String
    public let reason: String

    public init(institution: String, reason: String) {
        self.institution = institution
        self.reason = reason
    }
}

/// One banner. Banks with the same trouble share it.
public enum SyncNotice: Hashable, Sendable {
    case offline
    /// The user has to act: renew these banks' permission.
    case consentExpired(institutions: [String])
    /// Nothing is wrong yet: these banks' permission runs out soon.
    case consentExpiring(institutions: [String])
    /// Nothing to do: these banks will be tried again.
    case banksNotAnswering(institutions: [String])
    case other(String)

    /// True for what is not trouble yet: Home says it, the working screens do not, and a refresh
    /// that only met this went fine.
    public var isHeadsUp: Bool {
        if case .consentExpiring = self { return true }
        return false
    }
}

public enum SyncNotices {
    /// The notices for `problems`, most pressing first: offline, then what the user must do
    /// now, then soon, then what fixes itself, then the rest. Offline hides the banks' troubles: without the
    /// server the app knows nothing new about them. Repeated problems count once.
    public static func from(_ problems: [SyncProblem]) -> [SyncNotice] {
        if problems.contains(.offline) { return [.offline] }
        var expired: [String] = []
        var expiring: [String] = []
        var notAnswering: [String] = []
        var others: [String] = []
        for problem in problems {
            switch problem {
            case .offline, .bankBlocked:
                break
            case .consentExpired(let institution):
                append(institution, to: &expired)
            case .consentExpiring(let institution):
                append(institution, to: &expiring)
            case .bankNotAnswering(let institution):
                append(institution, to: &notAnswering)
            case .other(let text):
                append(text, to: &others)
            }
        }
        // Two permissions with one bank, one run out: that one speaks for both.
        expiring.removeAll(where: expired.contains)
        var notices: [SyncNotice] = []
        if !expired.isEmpty { notices.append(.consentExpired(institutions: expired)) }
        if !expiring.isEmpty { notices.append(.consentExpiring(institutions: expiring)) }
        if !notAnswering.isEmpty { notices.append(.banksNotAnswering(institutions: notAnswering)) }
        return notices + others.map(SyncNotice.other)
    }

    /// The banks that refused for now, once each: none when offline, since then the app knows
    /// nothing new about them.
    public static func blockedBanks(in problems: [SyncProblem]) -> [BlockedBank] {
        if problems.contains(.offline) { return [] }
        var blocked: [BlockedBank] = []
        for case .bankBlocked(let institution, let reason) in problems {
            let bank = BlockedBank(institution: institution, reason: reason)
            if !blocked.contains(bank) { blocked.append(bank) }
        }
        return blocked
    }

    private static func append(_ value: String, to list: inout [String]) {
        if !list.contains(value) { list.append(value) }
    }
}

/// What a pull to refresh says when it ends, once, in a toast that leaves by itself: what came,
/// or that there was nothing to bring. A banner, when there is one, already says what went wrong.
public enum RefreshOutcome: Hashable, Sendable {
    /// New movements arrived from the banks.
    case newMovements(Int)
    /// Every bank answered and nothing was new.
    case upToDate
    /// Nothing new: these banks refused for now (synced a moment ago, daily limit).
    case blocked([BlockedBank])
    /// Nothing to add: a banner speaks (offline, a bank not answering), or the refresh was
    /// dropped.
    case silent

    /// `newMovements`: what the banks brought, all together; `problems`: what the refresh met.
    public static func from(newMovements: Int, problems: [SyncProblem]) -> RefreshOutcome {
        if newMovements > 0 { return .newMovements(newMovements) }
        if SyncNotices.from(problems).contains(where: { !$0.isHeadsUp }) { return .silent }
        let blocked = SyncNotices.blockedBanks(in: problems)
        return blocked.isEmpty ? .upToDate : .blocked(blocked)
    }
}
