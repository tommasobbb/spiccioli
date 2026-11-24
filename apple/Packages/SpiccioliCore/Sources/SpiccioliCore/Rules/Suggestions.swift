import Foundation

// Suggestions (suggerimenti, rule 7): links the app is not sure enough to make on its own, so it
// asks. They are computed again every time from the data; only my answers are kept. A "yes"
// becomes the edit it suggests, a "no" a `DismissedSuggestion`, synced so the suggestion does
// not come back on the other device either.
//
// - Merge: a movement I typed and one from the bank on the same account, a few days apart, that
//   `Reconciliation` does not merge on its own: more candidates, or an amount that differs a
//   little (a tip), or both carrying meaning of mine.
// - Transfer: two movements from sources on two of my accounts, the same money leaving one and
//   entering the other (a top-up of Revolut from the bank). Always asked, for now.
// - Refund: money that came in and an expense split with an open advance it may pay back
//   (`RefundSuggestions`). One side is a split, not a movement. Always asked.
// - Event: an expense paid in an event's days (`EventSuggestions`), asked only in the event.

/// One suggestion: what it links, smaller id first, so every device sees the same one.
public struct Suggestion: Identifiable, Hashable, Sendable {
    public let kind: SuggestionKind
    public let a: UUID
    public let b: UUID

    public init(_ kind: SuggestionKind, _ first: UUID, _ second: UUID) {
        self.kind = kind
        (a, b) = first.uuidString < second.uuidString ? (first, second) : (second, first)
    }

    public init(_ dismissed: DismissedSuggestion) {
        self.init(dismissed.kind, dismissed.a, dismissed.b)
    }

    /// Derived from the pair: the same "no" has the same id on every device.
    public var id: UUID { UUID.derived(from: a, purpose: "dismissed-\(kind.rawValue)-\(b)") }

    /// The "no" to keep.
    public var dismissed: DismissedSuggestion {
        DismissedSuggestion(id: id, kind: kind, a: a, b: b)
    }

    /// Whether it is about this movement, or one of its splits (a refund names the expense
    /// split).
    public func involves(_ block: MovementBlock) -> Bool {
        [a, b].contains { id in id == block.id || block.splits.contains { $0.id == id } }
    }
}

public enum Suggestions {
    /// How much a typed amount may differ from the bank's to suggest a merge: 20% of the larger.
    public static let maxDifference: Decimal = 0.2

    /// What to ask about now, leaving out what I already said no to.
    public static func suggestions(
        for blocks: [MovementBlock], dismissed: [DismissedSuggestion]
    ) -> [Suggestion] {
        let refused = Set(dismissed.map(Suggestion.init))
        let live = blocks.filter {
            $0.movement.mergedInto == nil && $0.movement.origin != .generated
        }
        let found =
            merges(in: live, dismissed: dismissed) + transfers(in: live) + refunds(in: live)
        return found.filter { !refused.contains($0) }
            .sorted { ($0.a.uuidString, $0.b.uuidString) > ($1.a.uuidString, $1.b.uuidString) }
    }

    /// The movements a suggestion is about, in the order of its ids: an id is a movement's, or
    /// one of its splits'. Fewer than two when one is not here any more.
    public static func blocks(of suggestion: Suggestion, in blocks: [MovementBlock])
        -> [MovementBlock]
    {
        [suggestion.a, suggestion.b].compactMap { id in
            blocks.first { $0.id == id || $0.splits.contains { $0.id == id } }
        }
    }

    /// The edits a "yes" makes. Nil when what it links is not here any more. `people` lets a
    /// refund say who sent it.
    public static func accept(
        _ suggestion: Suggestion, in blocks: [MovementBlock], people: [Person] = [],
        newID: () -> UUID
    ) -> [Mutation]? {
        if suggestion.kind == .refund {
            return acceptRefund(suggestion, in: blocks, people: people, newID: newID)
        }
        guard let first = blocks.first(where: { $0.id == suggestion.a }),
            let second = blocks.first(where: { $0.id == suggestion.b })
        else { return nil }
        switch suggestion.kind {
        case .merge:
            guard let typed = [first, second].first(where: \.isTyped),
                let sourced = [first, second].first(where: { !$0.isTyped })
            else { return nil }
            return Reconciliation.mutations(merging: typed, with: sourced, newID: newID)
        case .transfer:
            var mutations: [Mutation] = [.linkTransfer(id: newID(), a: first.id, b: second.id)]
            for (half, other) in [(first, second), (second, first)] {
                guard var split = half.splits.first, half.splits.count == 1 else { continue }
                split.kind = .transfer
                split.categoryID = nil
                split.transferAccountID = other.movement.accountID
                split.classifiedBy = .user
                guard split != half.splits[0] else { continue }
                mutations.append(
                    .replaceSplits(
                        id: newID(), movementID: half.id, baseSplitsVersion: half.splitsVersion,
                        splits: [split]))
            }
            return mutations
        case .refund:
            return nil  // above: one side is a split
        case .event:
            return nil  // one side is an event: `EventSuggestions.accept`
        }
    }

    /// The "no" to send.
    public static func dismiss(_ suggestion: Suggestion, newID: () -> UUID) -> Mutation {
        .dismissSuggestion(id: newID(), dismissed: suggestion.dismissed)
    }

    // MARK: Finding them

    static func merges(
        in blocks: [MovementBlock], dismissed: [DismissedSuggestion] = []
    ) -> [Suggestion] {
        let sure = Set(
            Reconciliation.pairs(in: blocks, dismissed: dismissed).map {
                Suggestion(.merge, $0.typed.id, $0.sourced.id)
            })
        let typed = blocks.filter(\.isTyped)
        let sourced = blocks.filter { $0.movement.sourceRecordID != nil }
        var found: [Suggestion] = []
        for mine in typed {
            for bank in sourced where mine.mayBeSamePayment(as: bank) {
                let suggestion = Suggestion(.merge, mine.id, bank.id)
                if !sure.contains(suggestion) { found.append(suggestion) }
            }
        }
        return found
    }

    static func transfers(in blocks: [MovementBlock]) -> [Suggestion] {
        let halves = blocks.filter {
            $0.movement.sourceRecordID != nil && $0.movement.transferWith == nil
                && $0.splits.count == 1
        }
        var found: [Suggestion] = []
        for (index, out) in halves.enumerated() {
            for into in halves[(index + 1)...] where out.mayBeTransfer(with: into) {
                found.append(Suggestion(.transfer, out.id, into.id))
            }
        }
        return found
    }
}

extension MovementBlock {
    /// Typed by me, and no source row has replaced its facts.
    var isTyped: Bool { movement.origin == .manual && movement.sourceRecordID == nil }

    /// Same account, same direction, a few days apart, amounts within `maxDifference`.
    func mayBeSamePayment(as other: MovementBlock) -> Bool {
        let (mine, theirs) = (movement.amount, other.movement.amount)
        guard movement.accountID == other.movement.accountID, mine.currency == theirs.currency,
            mine.isNegative == theirs.isNegative,
            movement.date.daysApart(from: other.movement.date) <= Reconciliation.maxDaysApart
        else { return false }
        let larger = max(abs(mine.amount), abs(theirs.amount))
        return abs(mine.amount - theirs.amount) <= larger * Suggestions.maxDifference
    }

    /// Two of my accounts, the same money leaving one and entering the other, a few days apart,
    /// and neither already says it is something other than this transfer.
    func mayBeTransfer(with other: MovementBlock) -> Bool {
        movement.accountID != other.movement.accountID
            && movement.amount == -other.movement.amount
            && movement.date.daysApart(from: other.movement.date) <= Reconciliation.maxDaysApart
            && fitsTransfer(to: other.movement.accountID)
            && other.fitsTransfer(to: movement.accountID)
    }

    /// Not classified by me, or classified by me as a transfer to that account (or to one I did
    /// not say yet).
    private func fitsTransfer(to accountID: UUID) -> Bool {
        splits.allSatisfy { split in
            split.classifiedBy == .auto
                || (split.kind == .transfer
                    && (split.transferAccountID == nil || split.transferAccountID == accountID))
        }
    }
}
