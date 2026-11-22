import Foundation
import Testing

@testable import SpiccioliCore

private let marco = Person(id: UUID(), name: "Marco")
private let luca = Person(id: UUID(), name: "Luca")
private let anna = Person(id: UUID(), name: "Anna")

/// An expense I paid, with who owes me (person, share I wrote).
private func owed(
    _ amount: String, _ mode: Advance.Mode, _ debtors: [(Person, String?)]
) -> Split {
    Split(
        id: UUID(), amount: eur(amount), kind: .expense, classifiedBy: .user,
        advance: Advance(
            mode: mode,
            debtors: debtors.map { Debtor(personID: $0.0.id, share: $0.1.map(eur)) }))
}

/// A refund from `sender` paying back these expenses.
private func back(_ amount: String, from sender: Person?, for expense: Split, _ paidBack: String)
    -> Split
{
    Split(
        id: UUID(), amount: eur(amount), kind: .refund, classifiedBy: .user,
        allocations: [RefundAllocation(expenseSplitID: expense.id, amount: eur(paidBack))],
        personID: sender?.id)
}

/// Money that came in from `counterparty`, still the rules'.
private func incoming(_ amount: String, from counterparty: String) -> MovementBlock {
    let split = Split(id: UUID(), amount: eur(amount), kind: nil, classifiedBy: .auto)
    return MovementBlock(
        movement: Movement(
            id: UUID(), accountID: UUID(), sourceRecordID: nil, date: day(22),
            bookingDate: day(22), amount: eur(amount), originalAmount: nil,
            baseAmount: eur(amount), counterparty: counterparty, description: "Bonifico",
            title: nil, status: .booked, origin: .source, review: .new, mergedInto: nil,
            transferWith: nil, createdAt: Date(timeIntervalSince1970: 0)),
        splits: [split], splitsVersion: 1)
}

private func shares(of expense: Split) -> [Decimal?] {
    Advances.debtorShares(of: expense, in: spending([expense]).movement).map(\.1)
}

@Suite("Advances: who owes me")
struct DebtorsTests {
    @Test func dividedBy4EachPersonOwesAQuarter() {
        let dinner = owed("-100", .equalSplit(parts: 4), [(marco, nil), (luca, nil)])

        #expect(shares(of: dinner) == [25, 25])
    }

    @Test func aShareIWroteWinsOverTheEqualOne() {
        let dinner = owed("-100", .equalSplit(parts: 4), [(marco, "40"), (luca, nil)])

        #expect(shares(of: dinner) == [40, 25])
    }

    @Test func myPartTheOthersShareWhatIDidNotWrite() {
        let dinner = owed("-100", .myPart(eur("10")), [(marco, "30"), (luca, nil), (anna, nil)])

        #expect(shares(of: dinner) == [30, 30, 30])
    }

    @Test func myPartTheRoundingGoesOnTheLast() {
        let dinner = owed("-10", .myPart(eur("0")), [(marco, nil), (luca, nil), (anna, nil)])

        #expect(
            shares(of: dinner) == [
                Decimal(string: "3.33"), Decimal(string: "3.33"),
                Decimal(string: "3.34"),
            ])
    }

    @Test func anEqualShareFollowsTheAmount() {
        let tipped = owed("-104", .equalSplit(parts: 4), [(marco, nil)])

        #expect(shares(of: tipped) == [26])
    }

    @Test func dontKnowYetHasNamesOnly() {
        let dinner = owed("-100", .unknown, [(marco, nil)])

        #expect(shares(of: dinner) == [nil])
    }

    @Test func whatAPersonGaveBackIsWhatTheirRefundsPayBack() throws {
        let dinner = owed("-100", .equalSplit(parts: 4), [(marco, nil), (luca, nil)])
        let expense = spending([dinner], on: day(20))
        let fromMarco = spending([back("25", from: marco, for: dinner, "25")], on: day(21))
        let fromSomeone = spending([back("25", from: nil, for: dinner, "25")], on: day(22))

        let status = Advances([expense, fromMarco, fromSomeone]).debtorStatus(
            of: dinner, in: expense.movement, baseCurrency: "EUR")

        #expect(status.map(\.personID) == [marco.id, luca.id])
        #expect(status.map(\.refunded) == [eur("25"), eur("0")])
        #expect(status.map(\.missing) == [eur("0"), eur("25")])
        #expect(status.map(\.isShareWritten) == [false, false])
    }

    @Test func case1TheDinnerSaysWhoStillOwesMe() throws {
        let dinner = owed("-100", .equalSplit(parts: 4), [(marco, nil), (luca, nil)])
        let expense = spending([dinner], on: day(30, month: 10))
        let fromMarco = spending([back("25", from: marco, for: dinner, "25")], on: day(5))
        let advances = Advances([expense, fromMarco])

        let status = try #require(
            advances.status(of: dinner, in: expense.movement, baseCurrency: "EUR"))
        let debtors = advances.debtorStatus(of: dinner, in: expense.movement, baseCurrency: "EUR")

        // Still 75 € expected in all: Marco paid back, Luca and the one I did not name not yet.
        #expect(status.missing == eur("50"))
        #expect(debtors.map(\.missing) == [eur("0"), eur("25")])
        #expect(advances.myShare(of: dinner, in: expense.movement) == -25)
    }

    // MARK: - What makes sense

    @Test(
        arguments: [
            (.equalSplit(parts: 4), [(marco, nil), (marco, nil)]),
            (.equalSplit(parts: 2), [(marco, nil), (luca, nil)]),
            (.myPart(eur("25")), [(marco, "-1")]),
            (.unknown, [(marco, "10")]),
        ] as [(Advance.Mode, [(Person, String?)])])
    func debtorsThatMakeNoSenseAreRefused(mode: Advance.Mode, debtors: [(Person, String?)]) {
        let dinner = owed("-100", mode, debtors)

        #expect(throws: AdvanceError.badDebtors) {
            try spending([dinner]).movement.checkAdvances([dinner])
        }
    }

    @Test func sharesMayNotAddUpToMoreThanIExpectBack() {
        let dinner = owed("-100", .myPart(eur("25")), [(marco, "50"), (luca, "30")])

        #expect(throws: AdvanceError.sharesExceedExpected) {
            try spending([dinner]).movement.checkAdvances([dinner])
        }
    }

    @Test func sharesThatFitAreFine() throws {
        let dinner = owed("-100", .equalSplit(parts: 4), [(marco, "40"), (luca, nil)])

        try spending([dinner]).movement.checkAdvances([dinner])
    }

    @Test func aWrittenShareAndAnEqualOneMayNotExceedWhatIExpectBack() {
        // Divided by 3, 66.67 € come back: 40 for Marco and an equal 33.33 for Luca is too much.
        let dinner = owed("-100", .equalSplit(parts: 3), [(marco, "40"), (luca, nil)])

        #expect(throws: AdvanceError.sharesExceedExpected) {
            try spending([dinner]).movement.checkAdvances([dinner])
        }
    }

    @Test func onlyARefundSaysWhoSentIt() {
        var income = Split(id: UUID(), amount: eur("25"), kind: .income, classifiedBy: .user)
        income.personID = marco.id

        #expect(throws: AdvanceError.personNotOnRefund) {
            try spending([income]).movement.checkAdvances([income])
        }
    }

    @Test func classifyingAsSomethingElseForgetsTheSender() throws {
        let refund = back("25", from: marco, for: owed("-100", .unknown, []), "25")

        let splits = try spending([refund]).classified(as: .income, category: nil)

        #expect(splits.map(\.personID) == [nil])
    }

    // MARK: - Who sent a refund

    @Test func theSenderIsTheOnlyDebtorNamedInTheCounterparty() {
        let dinner = owed("-100", .equalSplit(parts: 4), [(marco, nil), (luca, nil)])
        let money = incoming("25", from: "MARCO ROSSI")

        let sender = Advances([spending([dinner])]).proposeSender(
            of: money.movement, for: [dinner.id], people: [marco, luca])

        #expect(sender == marco.id)
    }

    @Test func noSenderWhenNobodyOrTwoFit() {
        let dinner = owed("-100", .equalSplit(parts: 4), [(marco, nil), (luca, nil)])
        let advances = Advances([spending([dinner])])

        let nobody = advances.proposeSender(
            of: incoming("25", from: "Satispay").movement, for: [dinner.id], people: [marco, luca])
        let both = advances.proposeSender(
            of: incoming("50", from: "Marco e Luca").movement, for: [dinner.id],
            people: [marco, luca])

        #expect(nobody == nil)
        #expect(both == nil)
    }

    @Test func someoneWhoDoesNotOweMeIsNotTheSender() {
        let dinner = owed("-100", .equalSplit(parts: 4), [(luca, nil)])

        let sender = Advances([spending([dinner])]).proposeSender(
            of: incoming("25", from: "MARCO ROSSI").movement, for: [dinner.id], people: [marco])

        #expect(sender == nil)
    }

    @Test func yesToASuggestedRefundSaysWhoSentIt() throws {
        let dinner = owed("-100", .equalSplit(parts: 4), [(marco, nil), (luca, nil)])
        let expense = spending([dinner], on: day(20))
        let money = incoming("25", from: "Bonifico da Marco Rossi")
        let suggestion = Suggestion(.refund, money.id, dinner.id)

        let mutations = try #require(
            Suggestions.accept(
                suggestion, in: [expense, money], people: [marco, luca], newID: { UUID() }))

        guard case .replaceSplits(_, _, _, let splits) = try #require(mutations.first) else {
            Issue.record("expected replaceSplits")
            return
        }
        #expect(splits.map(\.personID) == [marco.id])
    }
}

@Suite("Advances: open debts, who still owes me")
struct OpenDebtsTests {
    func debts(_ blocks: [MovementBlock]) -> [OpenDebt] {
        Advances(blocks).openDebts(baseCurrency: "EUR")
    }

    @Test func eachPersonOwesTheirShareSinceTheOldestExpense() {
        let dinner = owed("-100", .equalSplit(parts: 3), [(marco, nil), (luca, nil)])
        let taxi = owed("-30", .equalSplit(parts: 2), [(marco, nil)])

        let result = debts([spending([dinner], on: day(10)), spending([taxi], on: day(3))])

        #expect(result.map(\.personID) == [marco.id, luca.id])
        #expect(result[0].missing == eur("48.33"))
        #expect(result[0].since == day(3))
        #expect(result[0].movementIDs.count == 2)
        #expect(result[1].missing == eur("33.33"))
        #expect(result[1].since == day(10))
    }

    @Test func whatTheySentBackIsNoLongerOwed() {
        let dinner = owed("-90", .equalSplit(parts: 3), [(marco, nil), (luca, nil)])
        let marcoPaid = back("30", from: marco, for: dinner, "30")

        let result = debts([spending([dinner]), spending([marcoPaid])])

        #expect(result.map(\.personID) == [luca.id])
        #expect(result[0].missing == eur("30.00"))
    }

    @Test func aSettledAdvanceOwesNothing() {
        let dinner = owed("-60", .equalSplit(parts: 2), [(marco, nil)])
        let refund = back("30", from: nil, for: dinner, "30")

        #expect(debts([spending([dinner]), spending([refund])]).isEmpty)
    }

    @Test func anAdvanceClosedByHandOwesNothing() {
        var dinner = owed("-60", .equalSplit(parts: 2), [(marco, nil)])
        dinner.advance?.closedOn = day(20)

        #expect(debts([spending([dinner])]).isEmpty)
    }

    @Test func peopleINeverNamedOweTheRestTogether() {
        let dinner = owed("-100", .equalSplit(parts: 4), [(marco, nil)])

        let result = debts([spending([dinner])])

        #expect(result.map(\.personID) == [marco.id, nil])
        #expect(result[1].missing == eur("50.00"))
    }

    @Test func iDontKnowYetIsOwedWithNoAmount() {
        let dinner = owed("-80", .unknown, [(anna, nil)])
        let nameless = owed("-20", .unknown, [])

        let result = debts([spending([dinner]), spending([nameless])])

        #expect(result.map(\.personID) == [anna.id, nil])
        #expect(result.allSatisfy { $0.hasUnknownShare && $0.missing == eur("0") })
    }
}
