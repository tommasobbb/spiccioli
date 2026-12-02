import Foundation
import Testing

@testable import SpiccioliCore

private func block(
    kind: SplitKind? = nil, classifiedBy: ClassifiedBy = .auto, review: Review = .new,
    origin: Origin = .source, transferAccountID: UUID? = nil
) -> MovementBlock {
    let amount = eur("-32.10")
    return MovementBlock(
        movement: Movement(
            id: UUID(), accountID: UUID(), sourceRecordID: UUID(), date: day(20),
            bookingDate: day(20), amount: amount, originalAmount: nil, baseAmount: amount,
            counterparty: "ESSELUNGA", description: "POS 1234", title: nil, status: .booked,
            origin: origin, review: review, mergedInto: nil, transferWith: nil,
            createdAt: Date(timeIntervalSince1970: 0)),
        splits: [
            Split(
                id: UUID(), amount: amount, kind: kind, classifiedBy: classifiedBy,
                transferAccountID: transferAccountID)
        ],
        splitsVersion: 7)
}

@Suite("What an action changed, to take it back")
struct MeaningChangeTests {
    @Test func aConfirmRemembersTheSplitsAndTheReview() throws {
        let before = block(kind: .expense)
        let after = before.confirmed(newID: UUID.init).reduce(before) { $0.applying($1) }

        let change = try #require(
            MeaningChange(of: [before.id], before: [before], after: [after]))

        let step = try #require(change.steps.first)
        #expect(step.before.splits.map(\.classifiedBy) == [.auto])
        #expect(step.before.review == .new)
        #expect(step.after.splits.map(\.classifiedBy) == [.user])
        #expect(step.after.review == .seen)
    }

    @Test func onlyTheMovementsTouchedAreIn() throws {
        let (one, other) = (block(kind: .expense), block(kind: .expense))
        let seen = [one, other].map { old in
            old.confirmed(newID: UUID.init).reduce(old) { $0.applying($1) }
        }

        let change = MeaningChange(of: [one.id], before: [one, other], after: seen)

        #expect(change?.steps.map(\.movementID) == [one.id])
    }

    @Test func aCategoryChangeTakesTheWholeSplitBack() throws {
        let before = block(kind: .refund, classifiedBy: .user, review: .seen)
        var after = before
        after.splits = try before.classified(as: .expense, category: nil)

        let change = MeaningChange(of: [before.id], before: [before], after: [after])

        #expect(change?.steps.first?.before.splits == before.splits)
    }

    @Test func rememberingTakesBackTheMovementsItsRuleSwept() throws {
        let (mine, swept, mineBefore) = (block(), block(), block(classifiedBy: .user))
        var (classified, sweptAfter, mineAfter) = (mine, swept, mineBefore)
        classified.splits = try mine.classified(as: .expense, category: nil)
        sweptAfter.splits[0].kind = .expense
        mineAfter.splits[0].kind = .expense  // changed elsewhere, not by the sweep
        let ruleID = UUID()

        let change = try #require(
            MeaningChange(
                of: [mine.id], before: [mine, swept, mineBefore],
                after: [classified, sweptAfter, mineAfter], ruleID: ruleID))

        #expect(Set(change.steps.map(\.movementID)) == [mine.id, swept.id])
        #expect(change.ruleID == ruleID)
    }

    @Test func aTransferThatLostItsAccountCannotBeTakenBack() throws {
        let before = block(kind: .transfer, classifiedBy: .user, transferAccountID: UUID())
        var after = before
        after.splits = try before.classified(as: .expense, category: nil)

        #expect(MeaningChange(of: [before.id], before: [before], after: [after]) == nil)
    }

    @Test func becomingATransferCanBeTakenBack() throws {
        let before = block(kind: .expense, classifiedBy: .user)
        var after = before
        after.splits = try before.classified(
            as: .transfer, category: nil, transferAccountID: UUID())

        #expect(MeaningChange(of: [before.id], before: [before], after: [after]) != nil)
    }

    @Test func nothingChangedIsNothingToTakeBack() {
        let same = block()
        #expect(MeaningChange(of: [same.id], before: [same], after: [same]) == nil)
    }

    @Test func aGeneratedHalfIsNeverPutBackByHand() {
        let before = block(kind: .transfer, origin: .generated)
        var after = before
        after.movement.review = .new
        after.splits[0].classifiedBy = .user
        #expect(MeaningChange(of: [before.id], before: [before], after: [after]) == nil)
    }
}
