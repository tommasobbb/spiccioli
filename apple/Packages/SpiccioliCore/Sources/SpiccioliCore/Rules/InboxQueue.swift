import Foundation

// The Inbox shows one thing at a time and the rest in a line behind it. Which one comes first is
// decided here: the questions, then the movements (`Inbox.waiting`), and what I do while I look
// at them, bringing one up or leaving it for later (`InboxQueue`).

/// One thing that waits in the Inbox: a question with a yes or no, or a movement to look at.
public enum InboxItem: Identifiable, Hashable, Sendable {
    case suggestion(Suggestion)
    case movement(MovementBlock)

    public var id: UUID {
        switch self {
        case .suggestion(let suggestion): suggestion.id
        case .movement(let block): block.id
        }
    }
}

extension Inbox {
    /// Everything that waits: the questions first (a yes may settle two movements at once), then
    /// the movements in their own order.
    public static func waiting(suggestions: [Suggestion], in blocks: [MovementBlock])
        -> [InboxItem]
    {
        suggestions.map(InboxItem.suggestion) + movements(in: blocks).map(InboxItem.movement)
    }
}

/// The order I give to what waits while the Inbox is open. It holds only ids and is never saved:
/// a new queue is the Inbox's own order again.
public struct InboxQueue: Hashable, Sendable {
    /// What has been on top, oldest first. The first one still waiting stays there: a movement
    /// that arrives meanwhile does not take its place under my finger, and one that "Annulla"
    /// brings back is on top again.
    private var wasOnTop: [UUID] = []
    /// What I left for later: at the end, in this order.
    private var postponed: [UUID] = []

    public init() {}

    /// `waiting` in this queue's order; the first is the one to show.
    public func ordered(_ waiting: [InboxItem]) -> [InboxItem] {
        let byID = Dictionary(waiting.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let last = postponed.compactMap { byID[$0] }
        let line = waiting.filter { !postponed.contains($0.id) } + last
        guard let top = wasOnTop.lazy.compactMap({ byID[$0] }).first else { return line }
        return [top] + line.filter { $0.id != top.id }
    }

    /// It is on top now: it stays there until it is settled, postponed, or another is brought up.
    public mutating func keepOnTop(_ id: UUID) {
        if !wasOnTop.contains(id) { wasOnTop.append(id) }
    }

    /// Puts it on top; the one that was there goes back to its place.
    public mutating func bringUp(_ id: UUID) {
        wasOnTop = [id]
        postponed.removeAll { $0 == id }
    }

    /// "Dopo": it goes to the end, after the ones postponed before it.
    public mutating func postpone(_ id: UUID) {
        wasOnTop.removeAll { $0 == id }
        postponed.removeAll { $0 == id }
        postponed.append(id)
    }
}
