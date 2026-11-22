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

extension MovementBlock {
    /// The block as it is once `mutation` applies, exactly as the server applies it.
    /// A mutation for another movement leaves it unchanged.
    public func applying(_ mutation: Mutation) -> MovementBlock {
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
        case .upsertCategory, .upsertRule, .deleteRule, .upsertAccount, .deleteMovement,
            .addBalanceSnapshot:
            break  // nothing to change on the block: the store adds or removes rows
        }
        return block
    }
}
