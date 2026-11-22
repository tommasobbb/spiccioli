import Foundation
import Testing

@testable import SpiccioliCore

/// A top-up of Revolut from the bank, linked with a "yes": both halves are transfers toward
/// each other's account, classified by me, seen.
private func linkedTopUp() -> (out: MovementBlock, into: MovementBlock) {
    var out = fromBank("-100.00", day: day(20))
    var into = fromBank("100.00", on: revolutAccount, day: day(21))
    let yes = Suggestions.accept(
        Suggestion(.transfer, out.id, into.id), in: [out, into], newID: { UUID.v7() })!
    for mutation in yes {
        out = out.applying(mutation)
        into = into.applying(mutation)
    }
    out.movement.review = .seen
    into.movement.review = .seen
    return (out, into)
}

private func replaced(_ mutations: [Mutation]) -> [UUID: [Split]] {
    var byMovement: [UUID: [Split]] = [:]
    for case .replaceSplits(_, let id, _, let splits) in mutations { byMovement[id] = splits }
    return byMovement
}

private func reviews(_ mutations: [Mutation]) -> [UUID: Review] {
    var byMovement: [UUID: Review] = [:]
    for case .setReview(_, let id, let review) in mutations { byMovement[id] = review }
    return byMovement
}

@Suite("Unlinking a transfer")
struct UnlinkTests {
    let ids: () -> UUID = { UUID.v7() }

    @Test func bothHalvesStopPointingToEachOther() throws {
        let (out, into) = linkedTopUp()
        #expect(out.movement.transferWith == into.id)

        let mutations = try #require(
            Unlink.mutations(unlinking: into, in: [out, into], newID: ids))

        guard case .unlinkTransfer(_, let a, let b) = mutations.first else {
            Issue.record("expected the unlink first")
            return
        }
        #expect((a, b) == (into.id, out.id))
        #expect(out.applying(mutations[0]).movement.transferWith == nil)
        #expect(into.applying(mutations[0]).movement.transferWith == nil)
    }

    @Test func aLinkToAThirdMovementIsNotUndone() {
        let (out, into) = linkedTopUp()
        let third = fromBank("100.00", on: revolutAccount, day: day(22))

        let unlink = Mutation.unlinkTransfer(id: UUID(), a: out.id, b: third.id)

        #expect(out.applying(unlink).movement.transferWith == into.id)
        #expect(third.applying(unlink).movement.transferWith == nil)
    }

    @Test func theTransferSplitsAreNotClassifiedAnyMore() throws {
        let (out, into) = linkedTopUp()

        let mutations = try #require(Unlink.mutations(unlinking: out, in: [out, into], newID: ids))

        let splits = replaced(mutations)
        #expect(splits[out.id]?.map(\.id) == out.splits.map(\.id))
        #expect(splits[out.id]?.map(\.amount) == [eur("-100.00")])
        #expect(splits[into.id]?.map(\.amount) == [eur("100.00")])
        for split in splits.values.flatMap({ $0 }) {
            #expect(split.kind == nil)
            #expect(split.classifiedBy == .auto)
            #expect(split.transferAccountID == nil)
        }
    }

    @Test func otherSplitsStayAsTheyAre() throws {
        var (out, into) = linkedTopUp()
        // 98 € went to Revolut, 2 € were a fee I classified myself.
        let fee = Split(id: UUID.v7(), amount: eur("-2.00"), kind: .expense, classifiedBy: .user)
        out.splits = [
            Split(
                id: out.splits[0].id, amount: eur("-98.00"), kind: .transfer, classifiedBy: .user,
                transferAccountID: revolutAccount.id),
            fee,
        ]

        let mutations = try #require(Unlink.mutations(unlinking: out, in: [out, into], newID: ids))

        let splits = try #require(replaced(mutations)[out.id])
        #expect(splits.map(\.kind) == [nil, .expense])
        #expect(splits[1] == fee)
    }

    @Test func aTransferTowardAnotherAccountStays() throws {
        var (out, into) = linkedTopUp()
        out.splits[0].transferAccountID = cashAccount.id  // I said so after the link

        let mutations = try #require(Unlink.mutations(unlinking: out, in: [out, into], newID: ids))

        #expect(replaced(mutations)[out.id] == nil)
        #expect(replaced(mutations)[into.id]?.map(\.kind) == [nil])
    }

    @Test func bothHalvesGoBackToTheInboxUnlessToLookAtAgain() throws {
        var (out, into) = linkedTopUp()
        into.movement.review = .needsReview

        let mutations = try #require(Unlink.mutations(unlinking: out, in: [out, into], newID: ids))

        #expect(reviews(mutations) == [out.id: .new])
    }

    @Test func thePairIsNeverSuggestedAgain() throws {
        let (out, into) = linkedTopUp()

        let mutations = try #require(Unlink.mutations(unlinking: out, in: [out, into], newID: ids))

        var blocks = [out, into]
        var dismissed: [DismissedSuggestion] = []
        for mutation in mutations {
            blocks = blocks.map { $0.applying(mutation) }
            if case .dismissSuggestion(_, let no) = mutation { dismissed.append(no) }
        }
        #expect(dismissed == [Suggestion(.transfer, out.id, into.id).dismissed])
        #expect(Suggestions.suggestions(for: blocks, dismissed: []).count == 1)  // without the no
        #expect(Suggestions.suggestions(for: blocks, dismissed: dismissed).isEmpty)
    }

    @Test func eachHalfCanStillBeLinkedToAnotherMovement() throws {
        let (out, wrong) = linkedTopUp()
        let right = fromBank("100.00", on: revolutAccount, day: day(20))

        let mutations = try #require(
            Unlink.mutations(unlinking: out, in: [out, wrong], newID: ids))

        var blocks = [out, wrong, right]
        var dismissed: [DismissedSuggestion] = []
        for mutation in mutations {
            blocks = blocks.map { $0.applying(mutation) }
            if case .dismissSuggestion(_, let no) = mutation { dismissed.append(no) }
        }
        let suggestions = Suggestions.suggestions(for: blocks, dismissed: dismissed)
        #expect(suggestions.contains(Suggestion(.transfer, out.id, right.id)))
        #expect(!suggestions.contains(Suggestion(.transfer, out.id, wrong.id)))
    }

    @Test func nothingToUndoWithoutALinkOrWithAGeneratedHalf() {
        let (out, into) = linkedTopUp()
        // A withdrawal: a transfer to Cash, whose other half the app generated.
        var withdrawal = fromBank("-50.00", day: day(20))
        withdrawal.splits[0].kind = .transfer
        withdrawal.splits[0].transferAccountID = cashAccount.id
        let cash = Transfers.half(of: withdrawal, split: withdrawal.splits[0], on: cashAccount)
        withdrawal.movement.transferWith = cash.id
        let alone = fromBank("-100.00", day: day(20))

        #expect(Unlink.mutations(unlinking: alone, in: [alone], newID: ids) == nil)
        #expect(Unlink.mutations(unlinking: withdrawal, in: [withdrawal, cash], newID: ids) == nil)
        #expect(Unlink.mutations(unlinking: cash, in: [withdrawal, cash], newID: ids) == nil)
        #expect(Unlink.mutations(unlinking: out, in: [out], newID: ids) == nil)  // not here
        #expect(Unlink.otherHalf(of: into, in: [out, into])?.id == out.id)
    }
}
