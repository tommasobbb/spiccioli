import Foundation
import Testing

@testable import SpiccioliCore

/// A movement from the bank, by default new, on 20 November, with one split.
private func block(
    on date: CalendarDay = day(20), review: Review = .new, origin: Origin = .source,
    mergedInto: UUID? = nil, kind: SplitKind? = nil, category: UUID? = nil,
    classifiedBy: ClassifiedBy = .auto, pieces: [String] = ["-32.10"], createdAt: TimeInterval = 0
) -> MovementBlock {
    let total = pieces.map { Decimal(string: $0)! }.reduce(0, +)
    let amount = eur("\(total)")
    return MovementBlock(
        movement: Movement(
            id: UUID(), accountID: UUID(), sourceRecordID: origin == .source ? UUID() : nil,
            date: date, bookingDate: date, amount: amount, originalAmount: nil,
            baseAmount: amount, counterparty: "ESSELUNGA", description: "POS 1234", title: nil,
            status: .booked, origin: origin, review: review, mergedInto: mergedInto,
            transferWith: nil, createdAt: Date(timeIntervalSince1970: createdAt)),
        splits: pieces.map {
            Split(
                id: UUID(), amount: eur($0), kind: kind, classifiedBy: classifiedBy,
                categoryID: category)
        },
        splitsVersion: 7)
}

@Suite("What waits in the Inbox")
struct InboxContentTests {
    @Test(arguments: [Review.new, .needsReview])
    func movementsNotSeenAreIn(_ review: Review) {
        let waiting = block(review: review)
        #expect(Inbox.movements(in: [waiting]) == [waiting])
    }

    @Test func seenMovementsAreOutEvenWhenNotClassified() {
        #expect(Inbox.movements(in: [block(review: .seen)]).isEmpty)
    }

    @Test func mergedMovementsAreOut() {
        #expect(Inbox.movements(in: [block(mergedInto: UUID())]).isEmpty)
    }

    @Test func generatedHalvesAreOut() {
        #expect(Inbox.movements(in: [block(origin: .generated)]).isEmpty)
    }

    @Test func toLookAtAgainComesFirstThenTheNewest() {
        let older = block(on: day(18))
        let newer = block(on: day(21))
        let sameDayLater = block(on: day(21), createdAt: 60)
        let again = block(on: day(1), review: .needsReview)
        let sorted = Inbox.movements(in: [older, newer, again, sameDayLater])
        #expect(sorted.map(\.id) == [again.id, sameDayLater.id, newer.id, older.id])
    }
}

@Suite("Confirming from the Inbox")
struct InboxConfirmTests {
    private func ids() -> () -> UUID { { UUID() } }

    @Test func aMeaningFromARuleBecomesMineAndSeen() throws {
        let category = UUID()
        let waiting = block(kind: .expense, category: category)
        let mutations = waiting.confirmed(newID: ids())
        #expect(mutations.count == 2)
        guard case .replaceSplits(_, let movementID, let base, let splits) = mutations[0] else {
            Issue.record("expected the splits first")
            return
        }
        #expect(movementID == waiting.id)
        #expect(base == 7)
        var mine = waiting.splits[0]
        mine.classifiedBy = .user
        #expect(splits == [mine])
        guard case .setReview(_, waiting.id, .seen) = mutations[1] else {
            Issue.record("expected seen")
            return
        }
    }

    @Test func aSplitStillToClassifyStaysAutomatic() {
        let mutations = block().confirmed(newID: ids())
        #expect(mutations.count == 1)
        guard case .setReview(_, _, .seen) = mutations.first else {
            Issue.record("expected only seen")
            return
        }
    }

    @Test func severalSplitsAreLeftAsTheyAre() {
        let mutations = block(kind: .expense, pieces: ["-30", "-2.10"]).confirmed(newID: ids())
        #expect(mutations.count == 1)
        guard case .setReview(_, _, .seen) = mutations.first else {
            Issue.record("expected only seen")
            return
        }
    }

    @Test func aSplitAlreadyMineOnlyBecomesSeen() {
        let mutations = block(review: .needsReview, kind: .expense, classifiedBy: .user)
            .confirmed(newID: ids())
        #expect(mutations.count == 1)
        guard case .setReview(_, _, .seen) = mutations.first else {
            Issue.record("expected only seen")
            return
        }
    }

    @Test func nothingToDoOnASeenMovementOfMine() {
        let seen = block(review: .seen, kind: .expense, classifiedBy: .user)
        #expect(seen.confirmed(newID: ids()).isEmpty)
    }

    @Test func rulesStopAfterAConfirm() throws {
        let category = UUID()
        var waiting = block(kind: .expense, category: category)
        for mutation in waiting.confirmed(newID: ids()) {
            switch mutation {
            case .replaceSplits(_, _, _, let splits): waiting.splits = splits
            case .setReview(_, _, let review): waiting.movement.review = review
            default: Issue.record("unexpected \(mutation)")
            }
        }
        let other = Category(
            id: UUID(), parentID: nil, kind: .expense, key: nil, name: "Altro", position: 0,
            archivedAt: nil)
        let engine = RuleEngine(
            rules: [rule("esselunga", category: other.id)], categories: [other])
        #expect(engine.mutations(for: [waiting], newID: ids()).isEmpty)
    }
}

@Suite("Confirming the whole Inbox")
struct InboxConfirmAllTests {
    @Test func onlyNewMovementsAreConfirmedAllAtOnce() {
        let new = block()
        let again = block(review: .needsReview)
        let seen = block(review: .seen)
        let merged = block(mergedInto: UUID())
        let generated = block(origin: .generated)
        let confirmable = Inbox.confirmable(in: [new, again, seen, merged, generated])
        #expect(confirmable == [new])
    }

    @Test func theyKeepTheInboxOrder() {
        let older = block(on: day(18))
        let newer = block(on: day(21))
        #expect(Inbox.confirmable(in: [older, newer]).map(\.id) == [newer.id, older.id])
    }
}

@Suite("Why a movement is to look at again")
struct ReviewReasonTests {
    @Test func theAmountChangedAndTheDifferenceWentOnTheLargestSplit() {
        let again = block(review: .needsReview, kind: .expense, pieces: ["-2.10", "-30"])
        #expect(again.reviewReason == .amountChanged(largestSplit: again.splits[1]))
    }

    @Test(arguments: [Review.new, .seen])
    func noReasonWhenThereIsNothingToLookAtAgain(_ review: Review) {
        #expect(block(review: review, pieces: ["-2.10", "-30"]).reviewReason == nil)
    }

    @Test func theLargestSplitIsTheOneTheDifferenceGoesOn() throws {
        let typed = block(kind: .expense, pieces: ["-2.10", "-30"])
        let realigned = typed.realigned(to: eur("-35"))
        let changed = realigned.splits.indices.first { realigned.splits[$0] != typed.splits[$0] }
        var again = typed
        again.splits = realigned.splits
        again.movement.review = .needsReview
        let index = try #require(changed)
        #expect(again.reviewReason == .amountChanged(largestSplit: again.splits[index]))
    }
}
