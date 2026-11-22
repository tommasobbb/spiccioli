import Foundation

// Level 2 of deduplication, on the device: "are these two movements the same payment?"
// (Modello dati, "Doppioni e sincronizzazione"; rules 6 and 9; case 4).
//
// A movement I typed (no source row) and one that came from a source are the same payment when
// they are on the same account, with the same amount, a few days apart. The app merges them on
// its own only when there is no doubt: each has exactly one candidate, and at most one of the two
// carries classifications of mine. Two movements from the same source are never merged here:
// Level 1 on the server already said they are different (two coffees on two days). Nor are two
// I said are different (a merge I dismissed or separated): they do not count as candidates, so
// my movement can still meet the bank's right row on its own.

public enum Reconciliation {
    /// How far apart the payment day and the bank's day may be.
    public static let maxDaysApart = 3

    /// The merges to make, as mutations: the survivor is the smaller id (rule 6), so every
    /// device picks the same one.
    public static func mutations(
        for blocks: [MovementBlock], dismissed: [DismissedSuggestion] = [], newID: () -> UUID
    ) -> [Mutation] {
        pairs(in: blocks, dismissed: dismissed).flatMap {
            mutations(merging: $0.typed, with: $0.sourced, newID: newID)
        }
    }

    /// Merging a movement I typed with the source's one: the mark (`mergeMovements`), then the
    /// meaning that survives. When only the typed one carries my classification, it moves to the
    /// survivor; when the survivor is the typed one, it gets the source's amount from the server.
    /// Either way the splits follow the source's amount (rule 1): a 30 € dinner that the bank
    /// says was 33 € with the tip.
    public static func mutations(
        merging typed: MovementBlock, with sourced: MovementBlock, newID: () -> UUID
    ) -> [Mutation] {
        let (survivor, merged) =
            typed.id.uuidString < sourced.id.uuidString ? (typed, sourced) : (sourced, typed)
        var mutations: [Mutation] = [
            .mergeMovements(id: newID(), survivorID: survivor.id, mergedID: merged.id)
        ]
        var meaning = survivor
        if merged.isMine, !survivor.isMine {
            meaning.splits = merged.splits.map { split in
                Split(
                    id: newID(), amount: split.amount, kind: split.kind,
                    classifiedBy: split.classifiedBy, categoryID: split.categoryID,
                    transferAccountID: split.transferAccountID)
            }
        }
        let realigned = meaning.realigned(to: sourced.movement.amount)
        guard realigned.splits != survivor.splits else { return mutations }
        mutations.append(
            .replaceSplits(
                id: newID(), movementID: survivor.id, baseSplitsVersion: survivor.splitsVersion,
                splits: realigned.splits))
        if realigned.needsReview {
            mutations.append(.setReview(id: newID(), movementID: survivor.id, review: .needsReview))
        }
        return mutations
    }

    /// Typed and sourced movements that are surely the same payment.
    static func pairs(in blocks: [MovementBlock], dismissed: [DismissedSuggestion] = []) -> [(
        typed: MovementBlock, sourced: MovementBlock
    )] {
        let refused = Set(dismissed.filter { $0.kind == .merge }.map(Suggestion.init))
        func candidates(_ a: MovementBlock, _ b: MovementBlock) -> Bool {
            a.isSamePayment(as: b) && !refused.contains(Suggestion(.merge, a.id, b.id))
        }
        let live = blocks.filter { $0.movement.mergedInto == nil }
        let typed = live.filter {
            $0.movement.origin == .manual && $0.movement.sourceRecordID == nil
        }
        let sourced = live.filter { $0.movement.sourceRecordID != nil }
        var result: [(MovementBlock, MovementBlock)] = []
        for candidate in typed {
            let matches = sourced.filter { candidates(candidate, $0) }
            guard matches.count == 1, let match = matches.first else { continue }
            // The other way round too: the bank's row must have only this typed candidate.
            guard typed.count(where: { candidates($0, match) }) == 1 else { continue }
            guard !(candidate.isMine && match.isMine) else { continue }
            result.append((candidate, match))
        }
        return result
    }

    /// The survivor as it will look once the server wrote the facts: the source's facts, the
    /// survivor's meaning, and what it is merged with. For showing a merge before the server
    /// confirms it.
    public static func merged(survivor: MovementBlock, other: MovementBlock) -> MovementBlock {
        var block = survivor
        guard survivor.movement.sourceRecordID == nil, other.movement.sourceRecordID != nil else {
            block.movement.merge = MergedPart(other.id, typed: other.movement)  // mine goes away
            return block
        }
        let facts = other.movement
        let mine = survivor.movement
        block.movement = Movement(
            id: mine.id, accountID: facts.accountID, sourceRecordID: facts.sourceRecordID,
            date: facts.date, bookingDate: facts.bookingDate, amount: facts.amount,
            originalAmount: facts.originalAmount, baseAmount: facts.baseAmount,
            counterparty: facts.counterparty, description: facts.description, title: mine.title,
            status: facts.status, origin: mine.origin, review: mine.review, mergedInto: nil,
            transferWith: mine.transferWith ?? facts.transferWith, createdAt: mine.createdAt,
            merge: MergedPart(other.id, typed: mine))
        return block
    }
}

extension MovementBlock {
    /// Same account, same amount, at most `maxDaysApart` days apart.
    func isSamePayment(as other: MovementBlock) -> Bool {
        movement.accountID == other.movement.accountID && movement.amount == other.movement.amount
            && movement.date.daysApart(from: other.movement.date) <= Reconciliation.maxDaysApart
    }

    /// Whether I classified any of it myself.
    var isMine: Bool { splits.contains { $0.classifiedBy == .user } }
}

extension CalendarDay {
    /// Whole days between two calendar days, whatever the order.
    func daysApart(from other: CalendarDay) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let utc = TimeZone(identifier: "UTC")!
        let days =
            calendar.dateComponents(
                [.day], from: startOfDay(in: utc), to: other.startOfDay(in: utc)
            ).day ?? 0
        return abs(days)
    }
}
