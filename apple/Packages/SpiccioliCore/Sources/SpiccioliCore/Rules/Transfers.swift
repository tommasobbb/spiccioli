import Foundation

// Transfers between my accounts (giroconti, case 2 of the data model). A split of kind transfer
// may say which account the money went to. Toward a manual account (Cash, meal vouchers) no
// source will ever tell the other half, so the Core generates it: the 200 € of a withdrawal
// appear on Cash. The two halves point to each other (`transferWith`).
// A wallet the bank feeds (PayPal) gets generated halves too, for money going to it only: PayPal
// never reports the top-up of a payment made with a card (case 3), so the card's 30 € appear on
// PayPal, next to the shop's −30 €.
// Toward a manual account in another currency (the dollar cash after a withdrawal abroad) the
// half is what the split says arrived (`transferAmount`, 100 USD for −92,30 €), worth what left
// the bank: the exchange cost what it cost, not the ECB's rate.
//
// Generating is declarative: from the splits, `Transfers` works out which halves should exist
// and compares them with the generated ones there are. Every device gets the same answer, so it
// can run after every edit and every sync; when everything is in place it changes nothing.

/// Why the accounts a block of splits transfers to cannot be right. Raw values are the
/// server's rejections.
public enum TransferError: String, Error, Equatable, Sendable {
    /// Only a transfer moves money to another account.
    case notATransfer = "transfer_account_not_a_transfer"
    case sameAccount = "transfer_to_same_account"
    /// A movement points to one other half only.
    case moreThanOne = "more_than_one_transfer_account"
}

extension Movement {
    /// The accounts `splits` move money to: only transfers name one, never this movement's own
    /// account, and at most one per movement.
    public func checkTransferAccounts(_ splits: [Split]) throws(TransferError) {
        let targets = splits.compactMap(\.transferAccountID)
        guard splits.allSatisfy({ $0.transferAccountID == nil || $0.kind == .transfer }) else {
            throw .notATransfer
        }
        guard !targets.contains(accountID) else { throw .sameAccount }
        guard targets.count <= 1 else { throw .moreThanOne }
    }
}

public enum Transfers {
    /// The generated half of `split` (a transfer of `block`) on `account`: the opposite amount
    /// (in another currency: what arrived), the same payment day, booked at once (cash is in my
    /// hand), seen, and a transfer back. Its ids come from the split's, so every device
    /// generates the same half.
    public static func half(of block: MovementBlock, split: Split, on account: Account)
        -> MovementBlock
    {
        let id = halfID(of: split)
        let source = block.movement
        let amount = arrived(split, on: account) ?? -split.amount
        // The opposite of the split's share of the source's value, rounded as the server does:
        // the transfer adds up to zero in the base currency too.
        let share = -Advances.baseAmount(of: split, in: source)
        let base = source.baseAmount.amount == source.amount.amount ? share : share.roundedToCents
        let baseAmount = (try? Money(base, currency: source.baseAmount.currency)) ?? amount
        let back = Split(
            id: UUID.derived(from: id, purpose: "transfer-half-split"), amount: amount,
            kind: .transfer, classifiedBy: .auto, transferAccountID: source.accountID)
        return MovementBlock(
            movement: Movement(
                id: id, accountID: account.id, sourceRecordID: nil, date: source.date,
                bookingDate: source.date, amount: amount, originalAmount: nil,
                baseAmount: baseAmount,
                counterparty: source.counterparty, description: source.description, title: nil,
                status: .booked, origin: .generated, review: .seen, mergedInto: nil,
                transferWith: source.id, createdAt: source.createdAt),
            splits: [back], splitsVersion: 0)
    }

    /// The id of the half `split` generates.
    static func halfID(of split: Split) -> UUID {
        UUID.derived(from: split.id, purpose: "transfer-half")
    }

    /// The halves that should exist for `blocks`, by id: one for each transfer split toward an
    /// account that takes generated halves (`generates`). Generated halves never generate halves.
    public static func halves(for blocks: [MovementBlock], accounts: [Account]) -> [UUID:
        MovementBlock]
    {
        let targets = Dictionary(
            accounts.filter(\.takesGeneratedHalves).map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first })
        var halves: [UUID: MovementBlock] = [:]
        for block in blocks
        where block.movement.mergedInto == nil && block.movement.origin != .generated {
            guard (try? block.movement.checkTransferAccounts(block.splits)) != nil else {
                continue
            }
            for split in block.splits where split.kind == .transfer && split.amount.amount != 0 {
                guard let target = split.transferAccountID, let account = targets[target],
                    generates(split, of: block, on: account)
                else { continue }
                let half = half(of: block, split: split, on: account)
                halves[half.id] = half
            }
        }
        return halves
    }

    /// On a manual account: a split in its currency, or one that says what arrived in the
    /// account's (`arrived`). On a fed wallet: only money leaving toward
    /// it, in the base currency (a wallet has no currency of its own, PayPal's is `XXX`), and only
    /// while the movement is not linked to a half a source sent: a top-up from the bank arrives
    /// on both sides, and is linked by the transfer suggestion.
    private static func generates(_ split: Split, of block: MovementBlock, on account: Account)
        -> Bool
    {
        guard account.isFedWallet else {
            return account.currency == split.amount.currency || arrived(split, on: account) != nil
        }
        let linked = block.movement.transferWith
        return split.amount.isNegative
            && split.amount.currency == block.movement.baseAmount.currency
            && (linked == nil || linked == halfID(of: split))
    }

    /// What `split` says arrived on `account`, in the account's currency when it is another one,
    /// with the opposite sign; nil when it says nothing that makes sense.
    public static func arrived(_ split: Split, on account: Account) -> Money? {
        guard let amount = split.transferAmount, amount != 0,
            (amount < 0) != split.amount.isNegative,
            account.currency != split.amount.currency,
            let arrived = try? Money(amount, currency: account.currency)
        else { return nil }
        return arrived
    }

    /// Whether a transfer of `movement` to `account` needs to say what arrived: a manual
    /// account in another currency (no source tells it, and the amount is not the opposite).
    public static func asksWhatArrived(on account: Account, from movement: Movement) -> Bool {
        account.isManual && account.currency != movement.amount.currency
    }

    /// What probably arrived on `account` from `block`, when the bank says it: a block of one
    /// split whose original amount (on the receipt) is in the account's currency, opposite.
    /// The split editor and the rules write it in; I can always change it. Nil when the account
    /// is in the movement's currency (the half is the opposite amount) or the bank did not say,
    /// and toward an account a bank feeds: its own movement says what arrived, and the server
    /// refuses the amount there.
    public static func suggestedAmount(for block: MovementBlock, to account: Account) -> Money? {
        guard asksWhatArrived(on: account, from: block.movement), block.splits.count == 1,
            let original = block.movement.originalAmount, original.currency == account.currency
        else { return nil }
        return -original
    }

    /// The edits that make the generated halves in `blocks` match the transfer splits: new
    /// halves, halves whose split changed (a pre-authorization settling for less), and halves
    /// left without a split (I changed my mind, the movement is gone). `newID` makes the
    /// mutations' ids.
    public static func mutations(
        for blocks: [MovementBlock], accounts: [Account], newID: () -> UUID
    ) -> [Mutation] {
        let wanted = halves(for: blocks, accounts: accounts)
        let existing = Dictionary(
            blocks.filter { $0.movement.origin == .generated }.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first })
        var mutations: [Mutation] = []
        for (id, half) in wanted.sorted(by: { $0.key.uuidString < $1.key.uuidString }) {
            guard let current = existing[id] else {
                mutations.append(
                    .upsertGeneratedMovement(id: newID(), block: half, baseSplitsVersion: 0))
                continue
            }
            guard !current.isSameHalf(as: half) else { continue }
            var updated = half
            updated.movement.title = current.movement.title
            updated.movement.review = current.movement.review
            updated.splitsVersion = current.splitsVersion
            mutations.append(
                .upsertGeneratedMovement(
                    id: newID(), block: updated, baseSplitsVersion: current.splitsVersion))
        }
        for id in existing.keys.sorted(by: { $0.uuidString < $1.uuidString })
        where wanted[id] == nil {
            mutations.append(.deleteMovement(id: newID(), movementID: id))
        }
        return mutations
    }
}

extension MovementBlock {
    /// Same facts, value and splits as `other`; title, review and versions do not count. The
    /// value follows the source's: the bank may settle it at another amount.
    fileprivate func isSameHalf(as other: MovementBlock) -> Bool {
        let (a, b) = (movement, other.movement)
        return (a.accountID, a.date, a.bookingDate, a.amount, a.counterparty, a.description)
            == (b.accountID, b.date, b.bookingDate, b.amount, b.counterparty, b.description)
            && a.baseAmount == b.baseAmount
            && a.transferWith == b.transferWith && splits == other.splits
    }
}
