// What to tell the user after a sync: one notice per kind of trouble, not one line per error
// ("Avvisi e stati": what happens, what it means, what to do). Pure: the app turns each notice
// into a banner with its own words.

/// Something that went wrong while syncing this device or a bank.
public enum SyncProblem: Hashable, Sendable {
    /// The server cannot be reached: no network, or the server is down.
    case offline
    /// The bank did not answer; the server tries again on its own.
    case bankNotAnswering(institution: String)
    /// The bank's permission ran out: only the user can renew it.
    case consentExpired(institution: String)
    /// The bank refused for now (daily limit, synced a moment ago): nothing to do.
    case bankBlocked(institution: String, reason: String)
    /// Anything else, already in words.
    case other(String)
}

/// One banner. Banks with the same trouble share it.
public enum SyncNotice: Hashable, Sendable {
    case offline
    /// The user has to act: renew these banks' permission.
    case consentExpired(institutions: [String])
    /// Nothing to do: these banks will be tried again.
    case banksNotAnswering(institutions: [String])
    /// Banks that refused for now, each with why ("limite di 4 aggiornamenti al giorno").
    case banksBlocked([BlockedBank])
    case other(String)

    public struct BlockedBank: Hashable, Sendable {
        public let institution: String
        public let reason: String
    }
}

public enum SyncNotices {
    /// The notices for `problems`, most pressing first: offline, then what the user must do,
    /// then what fixes itself, then the rest. Offline hides the banks' troubles: without the
    /// server the app knows nothing new about them. Repeated problems count once.
    public static func from(_ problems: [SyncProblem]) -> [SyncNotice] {
        if problems.contains(.offline) { return [.offline] }
        var expired: [String] = []
        var notAnswering: [String] = []
        var blocked: [SyncNotice.BlockedBank] = []
        var others: [String] = []
        for problem in problems {
            switch problem {
            case .offline:
                break
            case .consentExpired(let institution):
                append(institution, to: &expired)
            case .bankNotAnswering(let institution):
                append(institution, to: &notAnswering)
            case .bankBlocked(let institution, let reason):
                let bank = SyncNotice.BlockedBank(institution: institution, reason: reason)
                if !blocked.contains(bank) { blocked.append(bank) }
            case .other(let text):
                append(text, to: &others)
            }
        }
        var notices: [SyncNotice] = []
        if !expired.isEmpty { notices.append(.consentExpired(institutions: expired)) }
        if !notAnswering.isEmpty { notices.append(.banksNotAnswering(institutions: notAnswering)) }
        if !blocked.isEmpty { notices.append(.banksBlocked(blocked)) }
        return notices + others.map(SyncNotice.other)
    }

    private static func append(_ value: String, to list: inout [String]) {
        if !list.contains(value) { list.append(value) }
    }
}
