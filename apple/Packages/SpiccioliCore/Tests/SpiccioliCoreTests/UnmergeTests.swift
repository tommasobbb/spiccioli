import Foundation
import Testing

@testable import SpiccioliCore

/// A dinner I typed for 30 € merged with the bank's 33 € row, as the device shows it after the
/// merge: my splits followed the bank's amount.
private func mergedDinner(bankFirst: Bool, splits: [String] = ["-30.00"]) -> (
    survivor: MovementBlock, typed: MovementBlock, bank: MovementBlock
) {
    let bank = fromBank(
        "-33.00", on: bankAccount, day: day(21),
        id: UUID.v7(now: Date() + (bankFirst ? -60 : 60)))
    var mine = typed("-30.00", on: bankAccount, day: day(20))
    mine.splits = splits.map {
        Split(id: UUID.v7(), amount: eur($0), kind: .expense, classifiedBy: .user)
    }
    let (first, other) = bankFirst ? (bank, mine) : (mine, bank)
    var survivor = Reconciliation.merged(survivor: first, other: other)
    survivor.splits = (bankFirst ? mine : survivor).realigned(to: eur("-33.00")).splits
    survivor.splitsVersion = 7
    return (survivor, mine, bank)
}

private func unmerge(_ mutations: [Mutation]) -> (
    survivor: MovementBlock, merged: MovementBlock, base: Int64
)? {
    for case .unmergeMovements(_, let survivor, let merged, let base) in mutations {
        return (survivor, merged, base)
    }
    return nil
}

@Suite("Separating a merge")
struct UnmergeTests {
    let ids: () -> UUID = { UUID.v7() }

    @Test func iTypedItFirstSoMyMovementGetsMyFactsAndKeepsMySplits() throws {
        let (survivor, mine, bank) = mergedDinner(bankFirst: false)
        #expect(survivor.id == mine.id)

        let mutations = try #require(Unmerge.mutations(separating: survivor, newID: ids))

        let (kept, gone, base) = try #require(unmerge(mutations))
        #expect(base == 7)
        #expect(kept.id == mine.id)
        #expect(kept.movement.amount == eur("-30.00"))
        #expect(kept.movement.counterparty == "Bar")
        #expect(kept.movement.sourceRecordID == nil)
        #expect(kept.splits.map(\.id) == survivor.splits.map(\.id))
        #expect(kept.splits.map(\.amount) == [eur("-30.00")])
        #expect(kept.splits.map(\.classifiedBy) == [.user])
        #expect(gone.id == bank.id)
        #expect(gone.movement.amount == eur("-33.00"))
        #expect(gone.movement.sourceRecordID == survivor.movement.sourceRecordID)
        #expect(gone.movement.review == .new)
        #expect(gone.splits.map(\.kind) == [nil])
        #expect(gone.splits.map(\.classifiedBy) == [.auto])
        #expect(
            mutations.contains { $0 == .setReview(id: $0.id, movementID: bank.id, review: .new) })
        #expect(
            mutations.contains {
                guard case .dismissSuggestion(_, let no) = $0 else { return false }
                return Suggestion(no) == Suggestion(.merge, mine.id, bank.id)
            })
    }

    @Test func theBankCameFirstSoMySplitsMoveBackToMyMovement() throws {
        let (survivor, mine, bank) = mergedDinner(bankFirst: true)
        #expect(survivor.id == bank.id)

        let mutations = try #require(Unmerge.mutations(separating: survivor, newID: ids))

        let (kept, gone, base) = try #require(unmerge(mutations))
        #expect(base == 7)
        #expect(kept.id == bank.id)
        #expect(kept.movement.amount == eur("-33.00"))
        #expect(kept.splits.map(\.kind) == [nil])
        #expect(gone.id == mine.id)
        #expect(gone.movement.amount == eur("-30.00"))
        #expect(gone.movement.origin == .manual)
        #expect(gone.splits.map(\.amount) == [eur("-30.00")])
        #expect(gone.splits.map(\.kind) == [.expense])
        #expect(Set(gone.splits.map(\.id)).isDisjoint(with: survivor.splits.map(\.id)))
    }

    @Test func splitsThatDoNotFollowOnTheirOwnAskForAReview() throws {
        let (survivor, mine, _) = mergedDinner(bankFirst: false, splits: ["-20.00", "-10.00"])

        let mutations = try #require(Unmerge.mutations(separating: survivor, newID: ids))

        let (kept, _, _) = try #require(unmerge(mutations))
        #expect(kept.splits.map(\.amount.amount).reduce(0, +) == -30)
        #expect(kept.movement.review == .needsReview)
        #expect(
            mutations.contains {
                $0 == .setReview(id: $0.id, movementID: mine.id, review: .needsReview)
            })
    }

    @Test func aMovementNothingWasMergedIntoHasNothingToSeparate() {
        #expect(Unmerge.mutations(separating: fromBank(), newID: ids) == nil)
    }

    @Test func aSeparatedPairIsNotMergedAgainButMyMovementMeetsTheRightRow() throws {
        let mine = typed("-30.00", on: bankAccount, day: day(20))
        let wrong = fromBank("-30.00", day: day(21))
        let no = Suggestion(.merge, mine.id, wrong.id).dismissed

        #expect(Reconciliation.mutations(for: [mine, wrong], dismissed: [no], newID: ids).isEmpty)
        #expect(Suggestions.suggestions(for: [mine, wrong], dismissed: [no]).isEmpty)

        let right = fromBank("-30.00", day: day(22))
        let mutations = Reconciliation.mutations(
            for: [mine, wrong, right], dismissed: [no], newID: ids)
        let merged = try #require(merges(mutations).first)
        #expect(Set([merged.survivor, merged.merged]) == [mine.id, right.id])
        #expect(Suggestions.suggestions(for: [mine, wrong, right], dismissed: [no]).isEmpty)
    }

    @Test func aMergeShownBeforeTheServerSaysWhatItIsMergedWith() {
        let (survivor, mine, _) = mergedDinner(bankFirst: true)

        #expect(survivor.movement.merge?.mergedID == mine.id)
        #expect(survivor.movement.merge?.amount == eur("-30.00"))
    }
}
