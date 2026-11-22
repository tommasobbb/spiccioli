import Foundation

// The Inbox (Da categorizzare): what I have not looked at yet. A movement is in it until its
// review says "seen" (decision log: "seen" is not "classified by me"). Confirming it is one tap:
// it becomes seen and, when a rule had already said what it is, that meaning becomes mine
// (rule 3: from then on rules only suggest). Suggestions live in the Inbox too, but they are
// computed by `Suggestions`; this file only knows about movements.

public enum Inbox {
    /// The movements to look at: not seen yet, not merged into another, not a generated half
    /// (those are born seen and follow the movement they come from). The ones to look at again
    /// come first, then the newest.
    public static func movements(in blocks: [MovementBlock]) -> [MovementBlock] {
        blocks.filter(\.isInInbox).sorted(by: comesFirst)
    }

    /// What "Conferma tutti" confirms: the new movements of the Inbox, in its order. The ones
    /// to look at again stay out on purpose: they are there so that I look at them.
    public static func confirmable(in blocks: [MovementBlock]) -> [MovementBlock] {
        movements(in: blocks).filter { $0.movement.review == .new }
    }

    private static func comesFirst(_ left: MovementBlock, _ right: MovementBlock) -> Bool {
        let (one, other) = (left.movement, right.movement)
        let (oneAgain, otherAgain) = (one.review == .needsReview, other.review == .needsReview)
        if oneAgain != otherAgain { return oneAgain }
        if one.date != other.date { return one.date > other.date }
        if one.createdAt != other.createdAt { return one.createdAt > other.createdAt }
        return one.id.uuidString > other.id.uuidString
    }
}

/// Why a movement is to look at again. Today there is one cause, so it is derived from the
/// splits rather than stored: the amount changed (a merge, an edit, Separa) while the movement
/// had several splits, and the difference went on the largest one (`realigned(to:)`).
public enum ReviewReason: Hashable, Sendable {
    case amountChanged(largestSplit: Split)
}

extension MovementBlock {
    /// Nil unless the movement is to look at again.
    public var reviewReason: ReviewReason? {
        guard movement.review == .needsReview, let largest = largestSplitIndex else { return nil }
        return .amountChanged(largestSplit: splits[largest])
    }

    /// Whether this movement waits in the Inbox.
    public var isInInbox: Bool {
        movement.review != .seen && movement.mergedInto == nil && movement.origin != .generated
    }

    /// The edits a "confirm" makes: seen, and a meaning a rule gave becomes mine. A split still
    /// to classify stays automatic (there is nothing to agree with, and a rule may classify it
    /// later); several splits or a split already mine are left as they are. Empty when there is
    /// nothing to do.
    public func confirmed(newID: () -> UUID) -> [Mutation] {
        var mutations: [Mutation] = []
        if movement.origin != .generated, splits.count == 1, var split = splits.first,
            split.classifiedBy == .auto, split.kind != nil
        {
            split.classifiedBy = .user
            mutations.append(
                .replaceSplits(
                    id: newID(), movementID: id, baseSplitsVersion: splitsVersion, splits: [split]))
        }
        if movement.review != .seen {
            mutations.append(.setReview(id: newID(), movementID: id, review: .seen))
        }
        return mutations
    }
}
