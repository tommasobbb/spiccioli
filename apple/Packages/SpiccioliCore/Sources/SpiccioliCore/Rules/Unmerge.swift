import Foundation

// Separating a merge (rule 6: "the facts I typed are kept, to split again"; decision log,
// 22 Nov). Two movements the app merged were not the same payment after all.
//
// The server puts the facts back: the source row on the bank's movement, what I typed on mine.
// What they mean is decided here, and travels in the same mutation so rule 1 holds right after:
// - my splits follow the movement I typed, realigned to the amount I typed;
// - the bank's movement starts over: not classified yet, not seen (it goes to the Inbox, and the
//   rules may classify it).
// Separating is also a "no" to that merge: the pair never merges again, on any device.

public enum Unmerge {
    /// The edits that separate `survivor` from the movement merged into it: the unmerge, the
    /// reviews, the "no". Nil when nothing is merged into it.
    public static func mutations(separating survivor: MovementBlock, newID: () -> UUID)
        -> [Mutation]?
    {
        guard let part = survivor.movement.merge else { return nil }
        let (typed, bank) = blocks(separating: survivor, part: part, newID: newID)
        let (kept, gone) = survivor.id == typed.id ? (typed, bank) : (bank, typed)
        var mutations: [Mutation] = [
            .unmergeMovements(
                id: newID(), survivor: kept, merged: gone,
                baseSplitsVersion: survivor.splitsVersion),
            .setReview(id: newID(), movementID: bank.id, review: .new),
        ]
        if typed.movement.review == .needsReview {
            mutations.append(.setReview(id: newID(), movementID: typed.id, review: .needsReview))
        }
        mutations.append(
            Suggestions.dismiss(Suggestion(.merge, survivor.id, part.mergedID), newID: newID))
        return mutations
    }

    /// The two movements as they will be once separated: mine with what I typed and my meaning,
    /// the bank's with its facts and a split not classified yet.
    static func blocks(
        separating survivor: MovementBlock, part: MergedPart, newID: () -> UUID
    ) -> (typed: MovementBlock, bank: MovementBlock) {
        let now = survivor.movement
        let survivorIsMine = now.origin == .manual  // I typed it first: it kept its id
        let typedID = survivorIsMine ? survivor.id : part.mergedID
        let bankID = survivorIsMine ? part.mergedID : survivor.id

        var typed = MovementBlock(
            movement: Movement(
                id: typedID, accountID: now.accountID, sourceRecordID: nil, date: part.date,
                bookingDate: part.date, amount: part.amount, originalAmount: nil,
                baseAmount: part.amount, counterparty: part.counterparty,
                description: part.description, title: survivorIsMine ? now.title : nil,
                status: .booked, origin: .manual, review: survivorIsMine ? now.review : .seen,
                mergedInto: nil, transferWith: survivorIsMine ? now.transferWith : nil,
                createdAt: now.createdAt),
            splits: survivor.splits.map { split in
                // My splits keep their ids only on the movement they already belong to.
                guard !survivorIsMine else { return split }
                return Split(
                    id: newID(), amount: split.amount, kind: split.kind,
                    classifiedBy: split.classifiedBy, categoryID: split.categoryID,
                    transferAccountID: split.transferAccountID)
            },
            splitsVersion: survivorIsMine ? survivor.splitsVersion : 0)
        let realigned = typed.realigned(to: part.amount)
        typed.splits = realigned.splits
        if realigned.needsReview { typed.movement.review = .needsReview }

        let bank = MovementBlock(
            movement: Movement(
                id: bankID, accountID: now.accountID, sourceRecordID: now.sourceRecordID,
                date: now.date, bookingDate: now.bookingDate, amount: now.amount,
                originalAmount: now.originalAmount, baseAmount: now.baseAmount,
                counterparty: now.counterparty, description: now.description,
                title: survivorIsMine ? nil : now.title, status: now.status, origin: .source,
                review: .new, mergedInto: nil,
                transferWith: survivorIsMine ? nil : now.transferWith,
                createdAt: now.createdAt),
            splits: [Split(id: newID(), amount: now.amount, kind: nil, classifiedBy: .auto)],
            splitsVersion: survivorIsMine ? 0 : survivor.splitsVersion)
        return (typed, bank)
    }
}

extension MergedPart {
    /// The facts I typed on `movement`, merged with the survivor under `mergedID`.
    init(_ mergedID: UUID, typed movement: Movement) {
        self.init(
            mergedID: mergedID, date: movement.date, amount: movement.amount,
            counterparty: movement.counterparty, description: movement.description)
    }
}
