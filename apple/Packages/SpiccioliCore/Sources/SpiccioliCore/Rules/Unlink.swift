import Foundation

// Unlinking a transfer (decision log, 22 Nov). Two movements from sources were linked as the
// halves of one transfer, but they are not: the "yes" to that suggestion was a mistake.
//
// Unlinking takes the "yes" back:
// - the server stops them pointing to each other (a fact);
// - on each half, the transfer splits toward the other's account are not classified any more,
//   and the half goes back to the Inbox (rules may classify it again, but never link it);
// - it is also a "no" to the pair: it is never suggested again, on any device. Each half can
//   still be linked to another movement (two top-ups of 50 €, linked the wrong way round).
//
// A generated half on a manual account is not unlinked here: it exists because its source's
// split is a transfer to that account, so it goes away when that split changes.

public enum Unlink {
    /// The movement `block` is linked to, when the link can be undone: both come from a source
    /// or were typed, neither was generated.
    public static func otherHalf(of block: MovementBlock, in blocks: [MovementBlock])
        -> MovementBlock?
    {
        guard let otherID = block.movement.transferWith, block.movement.origin != .generated,
            let other = blocks.first(where: { $0.id == otherID }),
            other.movement.origin != .generated
        else { return nil }
        return other
    }

    /// The edits that unlink `block` from its other half: the unlink, both halves' splits and
    /// reviews, the "no". Nil when there is nothing to undo (see `otherHalf`).
    public static func mutations(
        unlinking block: MovementBlock, in blocks: [MovementBlock], newID: () -> UUID
    ) -> [Mutation]? {
        guard let other = otherHalf(of: block, in: blocks) else { return nil }
        var mutations: [Mutation] = [.unlinkTransfer(id: newID(), a: block.id, b: other.id)]
        for (half, toward) in [(block, other), (other, block)] {
            let splits = notTransfers(half.splits, toward: toward.movement.accountID)
            if splits != half.splits {
                mutations.append(
                    .replaceSplits(
                        id: newID(), movementID: half.id, baseSplitsVersion: half.splitsVersion,
                        splits: splits))
            }
            if half.movement.review == .seen {  // one to look at again stays so
                mutations.append(.setReview(id: newID(), movementID: half.id, review: .new))
            }
        }
        mutations.append(
            Suggestions.dismiss(Suggestion(.transfer, block.id, other.id), newID: newID))
        return mutations
    }

    /// The splits with every transfer toward `account` not classified yet: same id, same amount.
    static func notTransfers(_ splits: [Split], toward account: UUID) -> [Split] {
        splits.map { split in
            guard split.kind == .transfer, split.transferAccountID == account else { return split }
            return Split(id: split.id, amount: split.amount, kind: nil, classifiedBy: .auto)
        }
    }
}
