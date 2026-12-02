import Foundation

/// Why a set of splits cannot belong to a movement.
public enum SplitsError: Error, Equatable, Sendable {
    case empty
    case wrongCurrency
    case doNotAddUp
}

extension Movement {
    /// Rule 1: at least one split, all in the movement's currency, adding up to its amount.
    public func checkSplits(_ splits: [Split]) throws(SplitsError) {
        guard !splits.isEmpty else { throw .empty }
        guard splits.allSatisfy({ $0.amount.currency == amount.currency }) else {
            throw .wrongCurrency
        }
        let total = splits.reduce(Decimal.zero) { $0 + $1.amount.amount }
        guard total == amount.amount else { throw .doNotAddUp }
    }
}

/// Why an advance or a refund's allocations cannot be on a split. The server refuses the same
/// (`advance_not_on_expense`, `bad_advance`, `bad_debtors`, `allocation_not_on_refund`,
/// `bad_allocation`, `allocations_exceed_refund`, `person_not_on_refund`); whether the shares
/// fit what I expect back only the Core knows.
public enum AdvanceError: Error, Equatable, Sendable {
    case notOnExpense
    /// Divided by fewer than 2.
    case tooFewParts
    /// My part below zero, or more than I paid.
    case myPartOutOfRange
    case allocationsNotOnRefund
    /// Zero or less, or the same expense twice.
    case badAllocation
    case allocationsExceedRefund
    /// The same person twice, a share below zero or with "I don't know yet", more people than
    /// the others in "divided by N".
    case badDebtors
    /// The shares I wrote add up to more than I expect back.
    case sharesExceedExpected
    /// Only a refund says who sent it.
    case personNotOnRefund
}

extension Movement {
    /// The advances and allocations of `splits` make sense: an advance only on an expense, with
    /// at least 2 parts or a part between zero and what I paid; allocations only on a refund,
    /// positive, one per expense, not more than the refund (in the base currency).
    public func checkAdvances(_ splits: [Split]) throws(AdvanceError) {
        for split in splits {
            let base = Advances.baseAmount(of: split, in: self)
            if let advance = split.advance {
                guard split.kind == .expense else { throw .notOnExpense }
                switch advance.mode {
                case .equalSplit(let parts):
                    guard parts >= 2 else { throw .tooFewParts }
                case .myPart(let part):
                    guard part.amount >= 0, part.amount <= abs(base) else {
                        throw .myPartOutOfRange
                    }
                case .unknown:
                    break
                }
                try checkDebtors(of: split, advance: advance)
            }
            if split.personID != nil, split.kind != .refund { throw .personNotOnRefund }
            guard !split.allocations.isEmpty else { continue }
            guard split.kind == .refund else { throw .allocationsNotOnRefund }
            let targets = Set(split.allocations.map(\.expenseSplitID))
            guard targets.count == split.allocations.count,
                split.allocations.allSatisfy({ $0.amount.amount > 0 })
            else { throw .badAllocation }
            let total = split.allocations.reduce(Decimal.zero) { $0 + $1.amount.amount }
            guard total <= abs(base) else { throw .allocationsExceedRefund }
        }
    }
}

extension Movement {
    fileprivate func checkDebtors(of split: Split, advance: Advance) throws(AdvanceError) {
        let debtors = advance.debtors
        let shares = debtors.compactMap(\.share?.amount)
        guard Set(debtors.map(\.personID)).count == debtors.count, shares.allSatisfy({ $0 >= 0 })
        else { throw .badDebtors }
        switch advance.mode {
        case .unknown:
            guard shares.isEmpty else { throw .badDebtors }
        case .equalSplit(let parts):
            guard debtors.count <= parts - 1 else { throw .badDebtors }
            fallthrough
        case .myPart:
            let expected = Advances.expected(of: split, in: self) ?? 0
            let cent = Decimal(string: "0.01")!
            let total = Advances.debtorShares(of: split, in: self).compactMap(\.1).reduce(0, +)
            guard shares.reduce(0, +) <= expected, total <= expected + cent else {
                throw .sharesExceedExpected
            }
        }
    }
}

/// Why the split editor cannot save the pieces as they are.
public enum SplitEditError: Error, Equatable, Sendable {
    /// A generated half follows the movement it comes from: it is changed there.
    case notEditable
    case zeroAmount
    /// Every piece goes the same way as the movement: a −202 € withdrawal splits into
    /// −200 € and −2 €, never into −210 € and +8 €.
    case wrongSign
    case categoryDoesNotFitKind
    case splits(SplitsError)
    case transfer(TransferError)
    case advance(AdvanceError)
}

extension Movement {
    /// What is left to split: the amount minus the pieces so far (zero when they add up).
    public func remainder(of splits: [Split]) throws(MoneyError) -> Money {
        var rest = amount
        for split in splits { rest = try rest.subtracting(split.amount) }
        return rest
    }
}

extension MovementBlock {
    /// The splits the split editor saves: `pieces` checked (rule 1, signs, categories,
    /// transfer accounts) and made mine where I changed them (rule 3). An advance stays only on
    /// an expense, allocations only on a refund, an event only on an expense or a refund, an
    /// accrual only on an expense, an income or a refund. A piece that keeps the
    /// id of an existing split is that split: unchanged, it stays as it was (an automatic one
    /// stays automatic); changed, it becomes mine. Keeping the id also keeps the generated
    /// half of a transfer, whose id comes from the split's.
    public func edited(_ pieces: [Split], categories: CategoryTree) throws(SplitEditError)
        -> [Split]
    {
        guard movement.origin != .generated else { throw .notEditable }
        let current = Dictionary(
            splits.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var edited: [Split] = []
        for var piece in pieces {
            guard piece.amount.amount != 0 else { throw .zeroAmount }
            guard piece.amount.isNegative == movement.amount.isNegative else { throw .wrongSign }
            if piece.kind != .transfer { piece.transferAccountID = nil }
            if piece.transferAccountID == nil { piece.transferAmount = nil }
            if piece.kind != .expense { piece.advance = nil }
            if piece.kind != .refund { piece.allocations = [] }
            if piece.kind != .expense && piece.kind != .refund { piece.eventID = nil }
            if piece.kind == .transfer || piece.kind == nil { piece.accrual = nil }
            do throws(ClassificationError) {
                try piece.checkCategory(piece.categoryID.flatMap { categories[$0] })
            } catch {
                throw .categoryDoesNotFitKind
            }
            if let old = current[piece.id] {
                piece.classifiedBy = old.classifiedBy
                if piece != old { piece.classifiedBy = .user }
            } else {
                piece.classifiedBy = .user
            }
            edited.append(piece)
        }
        do throws(SplitsError) {
            try movement.checkSplits(edited)
        } catch {
            throw .splits(error)
        }
        do throws(TransferError) {
            try movement.checkTransferAccounts(edited)
        } catch {
            throw .transfer(error)
        }
        do throws(AdvanceError) {
            try movement.checkAdvances(edited)
        } catch {
            throw .advance(error)
        }
        return edited
    }
}

extension MovementBlock {
    /// The block as it is once `mutation` applies, exactly as the server applies it.
    /// A mutation for another movement leaves it unchanged.
    public func applying(_ mutation: Mutation) -> MovementBlock {
        if case .linkTransfer(_, let a, let b) = mutation {  // it changes two blocks
            var block = self
            if movement.id == a { block.movement.transferWith = b }
            if movement.id == b { block.movement.transferWith = a }
            return block
        }
        if case .unlinkTransfer(_, let a, let b) = mutation {  // two as well
            var block = self
            if movement.id == a, movement.transferWith == b { block.movement.transferWith = nil }
            if movement.id == b, movement.transferWith == a { block.movement.transferWith = nil }
            return block
        }
        if case .unmergeMovements(_, let survivor, let merged, _) = mutation {  // two as well
            for whole in [survivor, merged] where whole.id == movement.id {
                return MovementBlock(
                    movement: whole.movement, splits: whole.splits, splitsVersion: splitsVersion)
            }
            return self
        }
        if case .deleteEvent(_, let eventID) = mutation {  // it can change any block
            var block = self
            for index in block.splits.indices where block.splits[index].eventID == eventID {
                block.splits[index].eventID = nil
            }
            return block
        }
        guard mutation.movementID == movement.id else { return self }
        var block = self
        switch mutation {
        case .setTitle(_, _, let title):
            let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            block.movement.title = trimmed.isEmpty ? nil : trimmed
        case .setReview(_, _, let review):
            block.movement.review = review
        case .replaceSplits(_, _, _, let splits):
            block.splits = splits
        case .upsertManualMovement(_, let whole, _), .upsertGeneratedMovement(_, let whole, _):
            block.movement = whole.movement
            block.splits = whole.splits
        case .mergeMovements(_, let survivorID, _):
            block.movement.mergedInto = survivorID
        case .upsertCategory, .upsertPerson, .upsertEvent, .deleteEvent, .upsertRule, .deleteRule,
            .upsertAccount, .renameAccount,
            .deleteMovement,
            .addBalanceSnapshot, .dismissSuggestion, .linkTransfer, .unlinkTransfer,
            .unmergeMovements, .setTrackingStart, .setHomeCards:
            break  // nothing to change on the block: the store adds or removes rows
        }
        return block
    }
}
