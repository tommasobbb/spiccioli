import Foundation

// Transfers between my accounts (giroconti, case 2 of the data model). A split of kind transfer
// may say which account the money went to. Toward a manual account (Cash, meal vouchers) no
// source will ever tell the other half, so the Core generates it: the 200 € of a withdrawal
// appear on Cash. The two halves point to each other (`transferWith`).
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
    /// The generated half of `split` (a transfer of `block`) on `account`: the opposite amount,
    /// the same payment day, booked at once (cash is in my hand), seen, and a transfer back.
    /// Its ids come from the split's, so every device generates the same half.
    public static func half(of block: MovementBlock, split: Split, on account: Account)
        -> MovementBlock
    {
        let id = UUID.derived(from: split.id, purpose: "transfer-half")
        let source = block.movement
        let amount = -split.amount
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

    /// The halves that should exist for `blocks`, by id: one for each transfer split toward a
    /// manual account in the movement's currency. Generated halves never generate halves.
    public static func halves(for blocks: [MovementBlock], accounts: [Account]) -> [UUID:
        MovementBlock]
    {
        let manual = Dictionary(
            accounts.filter(\.isManual).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }
        )
        var halves: [UUID: MovementBlock] = [:]
        for block in blocks
        where block.movement.mergedInto == nil && block.movement.origin != .generated {
            guard (try? block.movement.checkTransferAccounts(block.splits)) != nil else {
                continue
            }
            for split in block.splits where split.kind == .transfer && split.amount.amount != 0 {
                guard let target = split.transferAccountID, let account = manual[target],
                    account.currency == split.amount.currency
                else { continue }
                let half = half(of: block, split: split, on: account)
                halves[half.id] = half
            }
        }
        return halves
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
    /// Same facts and splits as `other`; title, review and versions do not count.
    fileprivate func isSameHalf(as other: MovementBlock) -> Bool {
        let (a, b) = (movement, other.movement)
        return (a.accountID, a.date, a.bookingDate, a.amount, a.counterparty, a.description)
            == (b.accountID, b.date, b.bookingDate, b.amount, b.counterparty, b.description)
            && a.transferWith == b.transferWith && splits == other.splits
    }
}
