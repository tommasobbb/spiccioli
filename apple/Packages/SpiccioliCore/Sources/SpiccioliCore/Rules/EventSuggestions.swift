import Foundation

// Event suggestions (suggerimenti per data): the expenses I paid in an event's days, proposed
// in the event's detail to put in it. A movement, not a split, is proposed: its id stays the same
// when its splits are written again, and a "yes" covers every free expense split of it. The
// pair is (movement, event); a "no" is a `DismissedSuggestion` of kind `event`, like the others.
//
// Only expenses: income and transfers (a withdrawal to Cash too) never go in an event by
// suggestion, a refund lowers the event by itself when it pays back one of its expenses, and a
// movement not classified yet is still in the Inbox. Kept apart from `Suggestions`, so they are
// not asked in the Inbox.

public enum EventSuggestions {
    /// The days whose expenses may belong to `event`: from its start to its end, or to today
    /// while it goes on. None without a start, or once archived.
    public static func days(of event: Event, today: CalendarDay) -> ClosedRange<CalendarDay>? {
        guard !event.isArchived, let start = event.startDate else { return nil }
        let end = event.endDate ?? today
        guard start <= end else { return nil }
        return start...end
    }

    /// The expenses to propose for `event`, newest payment first (the order of its movements),
    /// leaving out what I already said no to.
    public static func candidates(
        for event: Event, in blocks: [MovementBlock], dismissed: [DismissedSuggestion],
        today: CalendarDay
    ) -> [Suggestion] {
        guard let days = days(of: event, today: today) else { return [] }
        let refused = Set(dismissed.map(Suggestion.init))
        return
            blocks
            .filter { days.contains($0.movement.date) && mayBelong($0, to: event) }
            .sorted { ($0.movement.date, $0.id.uuidString) > ($1.movement.date, $1.id.uuidString) }
            .map { Suggestion(.event, $0.id, event.id) }
            .filter { !refused.contains($0) }
    }

    /// The edit a "yes" makes: the event on every expense split of the movement that has none,
    /// made mine (rule 3). Nil when the movement is not here any more or has nothing to add.
    public static func accept(
        _ suggestion: Suggestion, in blocks: [MovementBlock], categories: CategoryTree,
        newID: () -> UUID
    ) -> Mutation? {
        guard suggestion.kind == .event,
            let block = blocks.first(where: { $0.id == suggestion.a || $0.id == suggestion.b })
        else { return nil }
        let eventID = block.id == suggestion.a ? suggestion.b : suggestion.a
        let pieces = block.splits.map { split in
            var split = split
            if isFree(split) { split.eventID = eventID }
            return split
        }
        guard pieces != block.splits, let splits = try? block.edited(pieces, categories: categories)
        else { return nil }
        return .replaceSplits(
            id: newID(), movementID: block.id, baseSplitsVersion: block.splitsVersion,
            splits: splits)
    }

    /// Money I spent, with at least one piece in no event, and nothing in this one yet.
    static func mayBelong(_ block: MovementBlock, to event: Event) -> Bool {
        hasFreeExpense(block) && !block.splits.contains { $0.eventID == event.id }
    }

    /// Money I spent with at least one piece in no event: neither generated (it follows its
    /// split) nor merged into another movement.
    static func hasFreeExpense(_ block: MovementBlock) -> Bool {
        block.movement.origin != .generated && block.movement.mergedInto == nil
            && block.splits.contains(where: isFree)
    }

    /// An expense split that went out and is in no event.
    static func isFree(_ split: Split) -> Bool {
        Advances.canPayForOthers(split) && split.eventID == nil
    }
}
