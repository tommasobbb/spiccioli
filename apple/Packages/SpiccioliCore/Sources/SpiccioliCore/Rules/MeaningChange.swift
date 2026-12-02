import Foundation

/// What one action of mine (a confirm, "Conferma tutti", a category) did to the meaning of some
/// movements, so that "Annulla" can put it back with a new edit: the one it takes back may
/// already be on the server. `ruleID`: the rule "Ricordalo" made, which goes away too.
public struct MeaningChange: Hashable, Sendable {
    public struct Step: Hashable, Sendable {
        public let movementID: UUID
        public let before: Meaning
        public let after: Meaning
    }

    /// A movement's splits, and whether I have seen it.
    public struct Meaning: Hashable, Sendable {
        public let splits: [Split]
        public let review: Review

        public init(of block: MovementBlock) {
            splits = block.splits
            review = block.movement.review
        }

        /// The order the splits are stored in says nothing.
        public func isSame(as other: Meaning) -> Bool {
            review == other.review && Set(splits) == Set(other.splits)
        }
    }

    public let steps: [Step]
    public let ruleID: UUID?

    /// What changed in `movementIDs` between `before` and `after`. With a `ruleID`, also the
    /// movements no one but automatisms touched that its sweep classified. Nil when there is
    /// nothing to take back, or when it could not be: a transfer that lost its account lost its
    /// generated half too, and the server never brings a deleted movement back.
    public init?(
        of movementIDs: Set<UUID>, before: [MovementBlock], after: [MovementBlock],
        ruleID: UUID? = nil
    ) {
        let now = Dictionary(after.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var steps: [Step] = []
        for old in before where old.movement.origin != .generated {
            guard let new = now[old.id] else { continue }
            let swept = ruleID != nil && old.isOnlyAutomatic && new.isOnlyAutomatic
            guard movementIDs.contains(old.id) || swept else { continue }
            let step = Step(movementID: old.id, before: Meaning(of: old), after: Meaning(of: new))
            guard !step.before.isSame(as: step.after) else { continue }
            guard step.keepsTransferAccounts else { return nil }
            steps.append(step)
        }
        guard !steps.isEmpty || ruleID != nil else { return nil }
        self.steps = steps
        self.ruleID = ruleID
    }
}

extension MeaningChange.Step {
    /// Every split that moved money to an account still does, to the same one.
    fileprivate var keepsTransferAccounts: Bool {
        before.splits.allSatisfy { old in
            old.transferAccountID == nil
                || after.splits.contains {
                    $0.id == old.id && $0.transferAccountID == old.transferAccountID
                }
        }
    }
}

extension MovementBlock {
    fileprivate var isOnlyAutomatic: Bool {
        splits.count == 1 && splits[0].classifiedBy == .auto
    }
}
