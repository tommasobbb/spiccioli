import Foundation
import Testing

@testable import SpiccioliCore

func eur(_ amount: String) -> Money {
    try! Money(parsing: amount, currency: "EUR")
}

func split(_ amount: String, kind: SplitKind? = .expense, id: UUID = UUID()) -> Split {
    Split(id: id, amount: eur(amount), kind: kind, classifiedBy: .user)
}

func coffee(id: UUID = UUID(), amount: String = "-1.20") -> MovementBlock {
    MovementBlock(
        movement: Movement(
            id: id, accountID: UUID(), sourceRecordID: nil,
            date: try! CalendarDay(year: 2026, month: 11, day: 20), bookingDate: nil,
            amount: eur(amount), originalAmount: nil, baseAmount: eur(amount),
            counterparty: "Bar", description: "Caffe", title: nil, status: .booked,
            origin: .source, review: .new, mergedInto: nil, transferWith: nil,
            createdAt: Date(timeIntervalSince1970: 0)),
        splits: [split(amount, kind: nil)],
        splitsVersion: 1)
}

@Suite("Rule 1: splits add up to the movement")
struct SplitsTests {
    @Test func splitsThatAddUpAreAccepted() throws {
        try coffee(amount: "-202.00").movement.checkSplits([split("-200"), split("-2.00")])
    }

    @Test func splitsThatDoNotAddUpAreRefused() {
        #expect(throws: SplitsError.doNotAddUp) {
            try coffee(amount: "-100").movement.checkSplits([split("-25"), split("-70")])
        }
    }

    @Test func noSplitsAreRefused() {
        #expect(throws: SplitsError.empty) { try coffee().movement.checkSplits([]) }
    }

    @Test func splitsInAnotherCurrencyAreRefused() {
        let dollars = Split(
            id: UUID(), amount: try! Money(parsing: "-1.20", currency: "USD"), kind: nil,
            classifiedBy: .user)
        #expect(throws: SplitsError.wrongCurrency) { try coffee().movement.checkSplits([dollars]) }
    }
}

@Suite("Applying a mutation to a movement block")
struct ApplyingMutationTests {
    @Test func titleIsTrimmedAndEmptyClearsIt() {
        let block = coffee()
        let id = block.movement.id

        #expect(
            block.applying(.setTitle(id: UUID(), movementID: id, title: " Colazione "))
                .movement.title == "Colazione")
        #expect(
            block.applying(.setTitle(id: UUID(), movementID: id, title: "  ")).movement.title
                == nil)
    }

    @Test func reviewAndSplitsAreReplaced() {
        let block = coffee()
        let id = block.movement.id
        let splits = [split("-1.00"), split("-0.20")]

        let edited =
            block
            .applying(.setReview(id: UUID(), movementID: id, review: .seen))
            .applying(
                .replaceSplits(id: UUID(), movementID: id, baseSplitsVersion: 1, splits: splits))

        #expect(edited.movement.review == .seen)
        #expect(edited.splits == splits)
        #expect(edited.splitsVersion == 1)  // only the server gives a new version
    }

    @Test func aMutationForAnotherMovementChangesNothing() {
        let block = coffee()

        #expect(block.applying(.setReview(id: UUID(), movementID: UUID(), review: .seen)) == block)
    }
}
