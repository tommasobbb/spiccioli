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

@Suite("The split editor")
struct SplitEditorTests {
    let fees = category("Commissioni")
    let salary = category("Stipendio", kind: .income)
    var tree: CategoryTree { CategoryTree([fees, salary]) }

    /// Case 2: the bank's −202 € withdrawal, still one automatic split.
    var atm: MovementBlock { fromBank("-202.00") }

    @Test func theRemainderIsWhatIsLeftToSplit() throws {
        let movement = atm.movement

        #expect(try movement.remainder(of: []) == eur("-202.00"))
        #expect(try movement.remainder(of: [split("-200.00")]) == eur("-2.00"))
        #expect(try movement.remainder(of: [split("-200.00"), split("-2.00")]) == eur("0"))
    }

    @Test func aWithdrawalSplitsIntoTheMoneyMovedAndTheFee() throws {
        // The first piece keeps the bank's split id: a half on Cash made from it survives.
        let block = atm
        let moved = Split(
            id: block.splits[0].id, amount: eur("-200.00"), kind: .transfer, classifiedBy: .auto,
            transferAccountID: cashAccount.id)
        let fee = Split(
            id: UUID(), amount: eur("-2.00"), kind: .expense, classifiedBy: .auto,
            categoryID: fees.id)

        let splits = try block.edited([moved, fee], categories: tree)

        #expect(splits.map(\.id) == [moved.id, fee.id])
        #expect(splits.map(\.classifiedBy) == [.user, .user])
        #expect(splits.map(\.transferAccountID) == [cashAccount.id, nil])
        #expect(
            Transfers.halves(
                for: [MovementBlock(movement: block.movement, splits: splits, splitsVersion: 4)],
                accounts: accounts
            ).count == 1)
    }

    @Test func anAdvanceStaysOnlyOnAnExpenseAndAllocationsOnlyOnARefund() throws {
        let block = atm
        let paidFor4 = Split(
            id: block.splits[0].id, amount: eur("-200.00"), kind: .expense, classifiedBy: .user,
            advance: Advance(mode: .equalSplit(parts: 4)),
            allocations: [RefundAllocation(expenseSplitID: UUID(), amount: eur("10"))])
        var nowAFee = paidFor4
        nowAFee.kind = .transfer

        let kept = try block.edited([paidFor4, split("-2.00")], categories: tree)
        let dropped = try block.edited([nowAFee, split("-2.00")], categories: tree)

        #expect(kept[0].advance == Advance(mode: .equalSplit(parts: 4)))
        #expect(kept[0].allocations.isEmpty)
        #expect(dropped[0].advance == nil)
    }

    @Test func aPieceIDidNotTouchStaysAutomatic() throws {
        var block = atm
        block.splits = [
            Split(id: UUID(), amount: eur("-200.00"), kind: .expense, classifiedBy: .auto),
            Split(id: UUID(), amount: eur("-2.00"), kind: .expense, classifiedBy: .auto),
        ]
        var changed = block.splits
        changed[1].categoryID = fees.id

        let splits = try block.edited(changed, categories: tree)

        #expect(splits.map(\.classifiedBy) == [.auto, .user])
    }

    @Test func onlyATransferKeepsItsAccount() throws {
        let block = atm
        let piece = Split(
            id: UUID(), amount: eur("-202.00"), kind: .expense, classifiedBy: .auto,
            transferAccountID: cashAccount.id)

        #expect(try block.edited([piece], categories: tree).first?.transferAccountID == nil)
    }

    @Test func piecesMustAddUpToTheMovement() {
        #expect(throws: SplitEditError.splits(.doNotAddUp)) {
            try atm.edited([split("-200.00"), split("-1.00")], categories: tree)
        }
        #expect(throws: SplitEditError.splits(.empty)) {
            try atm.edited([], categories: tree)
        }
    }

    @Test func aPieceOfZeroIsRefused() {
        #expect(throws: SplitEditError.zeroAmount) {
            try atm.edited([split("-202.00"), split("0")], categories: tree)
        }
    }

    @Test func everyPieceGoesTheSameWayAsTheMovement() {
        #expect(throws: SplitEditError.wrongSign) {
            try atm.edited([split("-210.00"), split("8.00")], categories: tree)
        }
    }

    @Test func aCategoryMustFitItsPiece() {
        var piece = split("-202.00")
        piece.categoryID = salary.id

        #expect(throws: SplitEditError.categoryDoesNotFitKind) {
            try atm.edited([piece], categories: tree)
        }
    }

    @Test func onlyOnePieceMayNameAnotherAccount() {
        let pieces = ["-100.00", "-102.00"].map {
            Split(
                id: UUID(), amount: eur($0), kind: .transfer, classifiedBy: .user,
                transferAccountID: cashAccount.id)
        }

        #expect(throws: SplitEditError.transfer(.moreThanOne)) {
            try atm.edited(pieces, categories: tree)
        }
    }

    @Test func aGeneratedHalfIsChangedFromWhereItComesFrom() {
        let half = Transfers.halves(for: [withdrawal()], accounts: accounts).values.first!

        #expect(throws: SplitEditError.notEditable) {
            try half.edited(half.splits, categories: tree)
        }
    }
}
