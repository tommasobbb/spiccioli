import Foundation

// "È un rimborso? Di cosa?": matching money that came in to the expenses it pays back, by hand.
// Here I choose; `RefundSuggestions` asks about the likeliest ones in "Da confermare".

/// An expense a refund could pay back, with where its advance stands.
public struct RefundCandidate: Hashable, Sendable, Identifiable {
    public let split: Split
    public let movement: Movement
    /// Nil for an expense with no advance and nothing paid back yet.
    public let status: AdvanceStatus?

    public var id: UUID { split.id }
    /// An advance still waiting for money: the likeliest to be paid back.
    public var isOpen: Bool { status?.state == .open }
}

extension Advances {
    /// The expenses `refund` could pay back: first the ones with an open advance (any date up
    /// to the refund's), newest first; then the other expenses of the refund's month and the two
    /// before, newest first (at most `recentLimit`). Those it already pays back are always there.
    public func refundCandidates(
        for refund: MovementBlock, splitID: UUID, in blocks: [MovementBlock],
        recentLimit: Int = 40
    ) -> [RefundCandidate] {
        let baseCurrency = refund.movement.baseAmount.currency
        let matched = Set(
            refund.splits.first { $0.id == splitID }?.allocations.map(\.expenseSplitID) ?? [])
        let since = CalendarMonth(containing: refund.movement.date).previous.previous.firstDay
        var open: [RefundCandidate] = []
        var recent: [RefundCandidate] = []
        for block in blocks
        where block.movement.mergedInto == nil && block.id != refund.id
            && block.movement.date <= refund.movement.date
        {
            for split in block.splits where split.kind == .expense {
                let candidate = RefundCandidate(
                    split: split, movement: block.movement,
                    status: status(of: split, in: block.movement, baseCurrency: baseCurrency))
                if candidate.isOpen {
                    open.append(candidate)
                } else if matched.contains(split.id) || block.movement.date >= since {
                    recent.append(candidate)
                }
            }
        }
        let newestFirst = { (a: RefundCandidate, b: RefundCandidate) in
            (a.movement.date, a.id.uuidString) > (b.movement.date, b.id.uuidString)
        }
        recent.sort(by: newestFirst)
        let kept = recent.enumerated().filter { index, candidate in
            index < recentLimit || matched.contains(candidate.id)
        }.map(\.element)
        return open.sorted(by: newestFirst) + kept
    }
}

extension MovementBlock {
    /// The splits once `splitID` is a refund paying back `allocations`: a refund, mine
    /// (rule 3), in `categoryID` (where the part not matched counts). Checked like the server.
    public func matchingRefund(
        _ splitID: UUID, to allocations: [RefundAllocation], categoryID: UUID?,
        from personID: UUID? = nil
    ) throws(AdvanceError) -> [Split] {
        var splits = splits
        guard let index = splits.firstIndex(where: { $0.id == splitID }) else { return splits }
        splits[index].kind = .refund
        splits[index].categoryID = categoryID
        splits[index].transferAccountID = nil
        splits[index].transferAmount = nil
        splits[index].advance = nil
        splits[index].allocations = allocations
        splits[index].personID = personID
        splits[index].classifiedBy = .user
        try movement.checkAdvances(splits)
        return splits
    }

    /// The split of money that came in that can be a refund: the only one, or the one already
    /// a refund. Nil for money that went out, or a movement split among other things.
    public var refundSplit: Split? {
        guard !movement.amount.isNegative, movement.origin != .generated else { return nil }
        if splits.count == 1 { return splits[0] }
        return splits.first { $0.kind == .refund }
    }
}
