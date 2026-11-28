import Foundation

// "Traccio da…": the first payment day the app shows. The bank brought months of old movements
// I don't want to look at; from that day on I use the app for real. A movement is shown or
// hidden whole, with its splits, by its payment day (`Movement.date`, the day lists, months and
// weeks count on), pending ones too.
// It is meaning, not a fact: the movements stay on the server and on the device, and only what
// I look at leaves them out (lists, Inbox, summary, events, the ritual, suggestions). Advances,
// balances, lookups by id and the rules always see everything: a December refund of a November
// dinner stays matched to it, and a November debt is still open.
// This is the only place that decides the cut.

public struct TrackingWindow: Hashable, Sendable {
    /// The first payment day shown; nil = every movement.
    public let start: CalendarDay?

    public init(start: CalendarDay?) {
        self.start = start
    }

    /// No cut: every movement is shown.
    public static let always = TrackingWindow(start: nil)

    /// Whether a movement paid on `day` is shown.
    public func isTracked(_ day: CalendarDay) -> Bool {
        start.map { day >= $0 } ?? true
    }

    public func isTracked(_ block: MovementBlock) -> Bool {
        isTracked(block.movement.date)
    }

    /// The blocks paid on the start day or later, in their order.
    public func shown(_ blocks: [MovementBlock]) -> [MovementBlock] {
        start == nil ? blocks : blocks.filter(isTracked)
    }

    /// How many live movements (not merged into another) are paid before the start.
    public func hiddenCount(in blocks: [MovementBlock]) -> Int {
        blocks.count { $0.movement.mergedInto == nil && !isTracked($0) }
    }

    /// The suggestions that are about at least one shown movement: a December refund of a
    /// November expense is still asked, a pair all before the start is not.
    public func shown(_ suggestions: [Suggestion], in blocks: [MovementBlock]) -> [Suggestion] {
        guard start != nil else { return suggestions }
        let tracked = shown(blocks)
        return suggestions.filter { suggestion in tracked.contains(where: suggestion.involves) }
    }
}
