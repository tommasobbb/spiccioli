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
// - Funding: PayPal paid by card (case 3). PayPal never reports the top-up, so the same money
//   leaves twice: −30 € on the card, −30 € to the shop on PayPal. A "yes" makes the card's row a
//   transfer to PayPal, and `Transfers` generates the +30 € there. Always asked, for now.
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
    /// How much the base values of two halves in different currencies may differ to suggest a
    /// transfer: 3% of the larger. The bank's or Revolut's exchange is not the ECB's.
    public static let maxExchangeDifference: Decimal = 0.03

    /// What to ask about now, leaving out what I already said no to. Without `accounts` there is
    /// no wallet to know about, so no funding.
    public static func suggestions(
        for blocks: [MovementBlock], dismissed: [DismissedSuggestion], accounts: [Account] = []
    ) -> [Suggestion] {
        let refused = Set(dismissed.map(Suggestion.init))
        let live = blocks.filter {
            $0.movement.mergedInto == nil && $0.movement.origin != .generated
        }
        let found =
            merges(in: live, dismissed: dismissed) + transfers(in: live) + refunds(in: live)
            + fundings(in: live, accounts: accounts)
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
    /// refund say who sent it, `accounts` tells a funding's wallet from its card.
    public static func accept(
        _ suggestion: Suggestion, in blocks: [MovementBlock], people: [Person] = [],
        accounts: [Account] = [], newID: () -> UUID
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
                guard let split = half.splits.first, half.splits.count == 1 else { continue }
                let transfer = split.madeTransfer(to: other.movement.accountID)
                guard transfer != split else { continue }
                mutations.append(
                    .replaceSplits(
                        id: newID(), movementID: half.id, baseSplitsVersion: half.splitsVersion,
                        splits: [transfer]))
            }
            return mutations
        case .funding:
            // Only the card's row changes; the half on the wallet is generated from it.
            let wallets = Set(accounts.filter(\.isFedWallet).map(\.id))
            guard let shop = [first, second].first(where: { wallets.contains($0.accountID) }),
                let card = [first, second].first(where: { !wallets.contains($0.accountID) }),
                let split = card.splits.first, card.splits.count == 1
            else { return nil }
            return [
                .replaceSplits(
                    id: newID(), movementID: card.id, baseSplitsVersion: card.splitsVersion,
                    splits: [split.madeTransfer(to: shop.accountID)])
            ]
        case .refund:
            return nil  // above: one side is a split
        case .event:
            return nil  // one side is an event: `EventSuggestions.accept`
        case .trip:
            return nil  // a yes creates an event: `TripSuggestions`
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

    /// Card payments that topped up a fed wallet to pay a shop: two outflows from sources, one
    /// on the wallet and one elsewhere, exactly the same amount (no fee, no exchange), a few
    /// days apart.
    static func fundings(in blocks: [MovementBlock], accounts: [Account]) -> [Suggestion] {
        let wallets = Set(accounts.filter(\.isFedWallet).map(\.id))
        let outflows = blocks.filter {
            $0.movement.sourceRecordID != nil && $0.movement.amount.isNegative
        }
        let shops = outflows.filter {
            wallets.contains($0.accountID) && $0.movement.transferWith == nil
        }
        var found: [Suggestion] = []
        for card in outflows where !wallets.contains(card.accountID) {
            for shop in shops where card.mayHaveFunded(shop) {
                found.append(Suggestion(.funding, card.id, shop.id))
            }
        }
        return found
    }
}

extension Split {
    /// This split as a transfer to `accountID`, said by me.
    fileprivate func madeTransfer(to accountID: UUID) -> Split {
        var split = self
        split.kind = .transfer
        split.categoryID = nil
        split.transferAccountID = accountID
        split.transferAmount = nil  // linked to a half a source sent, which says what arrived
        split.classifiedBy = .user
        return split
    }
}

extension MovementBlock {
    fileprivate var accountID: UUID { movement.accountID }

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
            && movesTheSameMoney(as: other)
            && movement.date.daysApart(from: other.movement.date) <= Reconciliation.maxDaysApart
            && fitsTransfer(to: other.movement.accountID)
            && other.fitsTransfer(to: movement.accountID)
    }

    /// The card's row of a payment `shop` made on a wallet: the same amount, a few days apart,
    /// not linked, one split that fits a transfer to the wallet and does not say it already
    /// (then the half is generated without asking).
    func mayHaveFunded(_ shop: MovementBlock) -> Bool {
        movement.amount == shop.movement.amount
            && movement.date.daysApart(from: shop.movement.date) <= Reconciliation.maxDaysApart
            && movement.transferWith == nil && splits.count == 1
            && fitsTransfer(to: shop.accountID)
            && splits[0].transferAccountID != shop.accountID
    }

    /// In one currency: exactly the opposite amount. In two (100 € out, 108,10 $ in): opposite
    /// ways, and values in the base currency within `maxExchangeDifference`.
    private func movesTheSameMoney(as other: MovementBlock) -> Bool {
        let (mine, theirs) = (movement, other.movement)
        guard mine.amount.currency != theirs.amount.currency else {
            return mine.amount == -theirs.amount
        }
        let (a, b) = (abs(mine.baseAmount.amount), abs(theirs.baseAmount.amount))
        guard mine.amount.isNegative != theirs.amount.isNegative, a > 0, b > 0 else {
            return false
        }
        return abs(a - b) <= max(a, b) * Suggestions.maxExchangeDifference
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
