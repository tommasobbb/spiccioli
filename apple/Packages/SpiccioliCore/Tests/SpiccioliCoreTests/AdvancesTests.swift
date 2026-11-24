import Foundation
import Testing

@testable import SpiccioliCore

/// An expense I paid, maybe for others too.
private func paid(
    _ amount: String, _ advance: Advance.Mode? = nil, closedOn: CalendarDay? = nil,
    in category: Category? = nil
) -> Split {
    Split(
        id: UUID(), amount: eur(amount), kind: .expense, classifiedBy: .user,
        categoryID: category?.id, advance: advance.map { Advance(mode: $0, closedOn: closedOn) })
}

/// A refund paying back these expenses (expense split, amount).
private func refund(
    _ amount: String, for allocations: [(Split, String)] = [], in category: Category? = nil
) -> Split {
    Split(
        id: UUID(), amount: eur(amount), kind: .refund, classifiedBy: .user,
        categoryID: category?.id,
        allocations: allocations.map {
            RefundAllocation(expenseSplitID: $0.0.id, amount: eur($0.1))
        })
}

private let october = CalendarMonth(containing: day(15, month: 10))
private let november = CalendarMonth(containing: day(15))

@Suite("Advances: my share of an expense (rule 5)")
struct AdvancesTests {
    /// My share of `dinner` once `back` (the refunds matched to it) came back, as spending.
    func share(of dinner: Split, back: [String] = []) -> Decimal {
        let expense = spending([dinner], on: day(30, month: 10))
        let refunds = back.map { spending([refund($0, for: [(dinner, $0)])]) }
        return -Advances([expense] + refunds).myShare(of: dinner, in: expense.movement)
    }

    @Test(
        arguments: [
            // No advance: what I paid, minus what came back (a return).
            (nil, [], "100"), (nil, ["30"], "70"),
            // Divided by 4: 25 € while open, whatever came back so far.
            (.equalSplit(parts: 4), [], "25"), (.equalSplit(parts: 4), ["50"], "25"),
            (.equalSplit(parts: 4), ["50", "25"], "25"),
            // More came back than expected: my share goes down.
            (.equalSplit(parts: 4), ["80"], "20"),
            // My part is 40 €.
            (.myPart(eur("40")), [], "40"), (.myPart(eur("40")), ["60"], "40"),
            // Don't know yet: what is left after the refunds so far.
            (.unknown, [], "100"), (.unknown, ["30", "45"], "25"),
        ] as [(Advance.Mode?, [String], String)])
    func myShareFollowsTheTable(mode: Advance.Mode?, back: [String], mine: String) {
        #expect(share(of: paid("-100", mode), back: back) == Decimal(string: mine))
    }

    @Test func closedByHandTheRestIsMine() {
        let closed = paid("-100", .equalSplit(parts: 4), closedOn: day(30))

        #expect(share(of: closed, back: ["50"]) == 50)
    }

    @Test func dividedBy3RoundsTheExpectedToTheCent() {
        let dinner = paid("-10", .equalSplit(parts: 3))

        #expect(
            Advances.expected(of: dinner, in: spending([dinner]).movement)
                == Decimal(string: "6.67"))
        #expect(share(of: dinner) == Decimal(string: "3.33"))
    }

    @Test func settledIsComputed() throws {
        let dinner = paid("-100", .equalSplit(parts: 4))
        let expense = spending([dinner], on: day(30, month: 10))
        let partly = spending([refund("50", for: [(dinner, "50")])])
        let rest = spending([refund("25", for: [(dinner, "25")])])

        let open = try #require(
            Advances([expense, partly]).status(
                of: dinner, in: expense.movement, baseCurrency: "EUR"))
        let settled = try #require(
            Advances([expense, partly, rest]).status(
                of: dinner, in: expense.movement, baseCurrency: "EUR"))

        #expect(open.state == .open)
        #expect((open.expected, open.refunded, open.myShare) == (eur("75"), eur("50"), eur("25")))
        #expect(settled.state == .settled)
        #expect(!settled.isProvisional)
    }

    @Test func dontKnowYetIsProvisionalUntilIClose() throws {
        let open = paid("-100", .unknown)
        let closed = paid("-100", .unknown, closedOn: day(30))
        let blocks = [spending([open]), spending([closed])]

        let advances = Advances(blocks)

        let openStatus = advances.status(of: open, in: blocks[0].movement, baseCurrency: "EUR")
        #expect(openStatus?.isProvisional == true)
        #expect(openStatus?.expected == nil)
        #expect(openStatus?.state == .open)
        let closedStatus = advances.status(of: closed, in: blocks[1].movement, baseCurrency: "EUR")
        #expect(closedStatus?.isProvisional == false)
        #expect(closedStatus?.state == .closed)
    }

    @Test func onlyMoneyThatWentOutCanBePaidForOthers() {
        var cameIn = paid("75")
        cameIn.kind = .expense
        var income = paid("-10")
        income.kind = .income

        #expect(Advances.canPayForOthers(paid("-100")))
        #expect(!Advances.canPayForOthers(cameIn))
        #expect(!Advances.canPayForOthers(income))
    }

    @Test func anExpenseWithNothingToSayHasNoStatus() {
        let plain = paid("-100")

        #expect(
            Advances([spending([plain])]).status(
                of: plain, in: spending([plain]).movement, baseCurrency: "EUR") == nil)
    }

    @Test func anAllocationToAnExpenseThatIsGoneCountsAsNotMatched() {
        let gone = paid("-100", .equalSplit(parts: 4))
        let back = refund("75", for: [(gone, "75")])

        #expect(Advances([spending([back])]).matched(back) == 0)
    }

    @Test func anAllocationToSomethingThatIsNoLongerAnExpenseCountsAsNotMatched() {
        var once = paid("-100")
        let back = refund("75", for: [(once, "75")])
        once.kind = .transfer

        #expect(Advances([spending([once]), spending([back])]).matched(back) == 0)
    }

    @Test func aMergedMovementPaysBackNothing() {
        let dinner = paid("-100", .equalSplit(parts: 4))
        var expense = spending([dinner])
        expense.movement.mergedInto = UUID()
        let back = refund("75", for: [(dinner, "75")])

        #expect(Advances([expense, spending([back])]).matched(back) == 0)
    }

    @Test func theRefundsOfAnExpenseAreListedOldestFirst() {
        let dinner = paid("-100", .equalSplit(parts: 4))
        let later = spending([refund("25", for: [(dinner, "25")])], on: day(10))
        let first = spending([refund("50", for: [(dinner, "50")])], on: day(2))

        let refunds = Advances([spending([dinner]), later, first]).refunds(of: dinner.id)

        #expect(refunds.map(\.amount) == [eur("50"), eur("25")])
        #expect(refunds.map(\.movement.id) == [first.id, later.id])
    }
}

@Suite("Advances: what is left of a refund and my proposed part")
struct RefundRestTests {
    private func allocation(_ amount: Money) -> RefundAllocation {
        RefundAllocation(expenseSplitID: UUID(), amount: amount)
    }

    @Test func nothingMatchedLeavesTheWholeRefund() throws {
        #expect(try Advances.unmatched(of: eur("50"), after: []) == eur("50"))
    }

    @Test func theMatchedPartsComeOff() throws {
        let rest = try Advances.unmatched(
            of: eur("50"), after: [allocation(eur("20")), allocation(eur("10.50"))])

        #expect(rest == eur("19.50"))
    }

    @Test func matchingMoreThanTheRefundLeavesANegativeRest() throws {
        let rest = try Advances.unmatched(of: eur("50"), after: [allocation(eur("60"))])

        #expect(rest == eur("-10"))
    }

    @Test func anAllocationInAnotherCurrencyIsAnError() throws {
        let dollars = try Money(10, currency: "USD")

        #expect(throws: MoneyError.currencyMismatch("EUR", "USD")) {
            try Advances.unmatched(of: eur("50"), after: [allocation(dollars)])
        }
    }

    @Test(arguments: [("10.00", "5.00"), ("10.01", "5.01"), ("0.01", "0.01"), ("33.33", "16.67")])
    func myPartStartsFromHalfToTheCent(paid: String, half: String) {
        #expect(Advances.proposedMyPart(paid: eur(paid)) == eur(half))
    }
}

@Suite("Advances: proposing how a refund pays back several expenses")
struct ProposeAllocationsTests {
    @Test func oneExpenseGetsTheWholeRefund() {
        let dinner = paid("-100", .equalSplit(parts: 4))

        let proposed = Advances([spending([dinner])]).proposeAllocations(
            of: eur("75"), refundSplitID: UUID(), to: [dinner.id])

        #expect(proposed == [RefundAllocation(expenseSplitID: dinner.id, amount: eur("75"))])
    }

    @Test func severalExpensesGetWhatIsMissingOnEach() {
        // Case 8: the hotel and the dinner, both for two.
        let hotel = paid("-400", .equalSplit(parts: 2))
        let dinner = paid("-60", .equalSplit(parts: 2))

        let proposed = Advances([spending([hotel]), spending([dinner])]).proposeAllocations(
            of: eur("230"), refundSplitID: UUID(), to: [hotel.id, dinner.id])

        #expect(proposed.map(\.amount) == [eur("200"), eur("30")])
    }

    @Test func whatOtherRefundsPaidBackIsNotMissingAnyMore() {
        let hotel = paid("-400", .equalSplit(parts: 2))
        let dinner = paid("-60", .equalSplit(parts: 2))
        let before = spending([refund("150", for: [(hotel, "150")])])

        let proposed = Advances([spending([hotel]), spending([dinner]), before])
            .proposeAllocations(of: eur("80"), refundSplitID: UUID(), to: [hotel.id, dinner.id])

        #expect(proposed.map(\.amount) == [eur("50"), eur("30")])
    }

    @Test func theRoundingGoesOnTheLast() {
        let a = paid("-10", .equalSplit(parts: 2))
        let b = paid("-10", .equalSplit(parts: 2))
        let c = paid("-10", .equalSplit(parts: 2))

        let proposed = Advances([spending([a]), spending([b]), spending([c])]).proposeAllocations(
            of: eur("10"), refundSplitID: UUID(), to: [a.id, b.id, c.id])

        #expect(proposed.map(\.amount) == [eur("3.33"), eur("3.33"), eur("3.34")])
    }

    @Test func withNothingMissingTheRefundGoesByWhatWasPaid() {
        let a = paid("-30")
        let b = paid("-10")
        let back = spending([refund("40", for: [(a, "30"), (b, "10")])])

        let proposed = Advances([spending([a]), spending([b]), back]).proposeAllocations(
            of: eur("20"), refundSplitID: UUID(), to: [a.id, b.id])

        #expect(proposed.map(\.amount) == [eur("15"), eur("5")])
    }
}

@Suite("Advances: what makes sense on a split")
struct CheckAdvancesTests {
    let dinner = spending([paid("-100")]).movement

    @Test(arguments: [
        (Advance.Mode.equalSplit(parts: 1), AdvanceError.tooFewParts),
        (.myPart(eur("-1")), .myPartOutOfRange),
        (.myPart(eur("100.01")), .myPartOutOfRange),
    ])
    func anAdvanceThatMakesNoSenseIsRefused(mode: Advance.Mode, error: AdvanceError) {
        #expect(throws: error) { try dinner.checkAdvances([paid("-100", mode)]) }
    }

    @Test func anAdvanceIsOnlyOnAnExpense() {
        var income = paid("-100", .unknown)
        income.kind = .income

        #expect(throws: AdvanceError.notOnExpense) { try dinner.checkAdvances([income]) }
    }

    @Test func allocationsAreOnlyOnARefundAndNotMoreThanIt() throws {
        let back = spending([refund("75")]).movement
        let target = paid("-100")
        var notARefund = refund("75", for: [(target, "75")])
        notARefund.kind = .income

        #expect(throws: AdvanceError.allocationsNotOnRefund) {
            try back.checkAdvances([notARefund])
        }
        #expect(throws: AdvanceError.allocationsExceedRefund) {
            try back.checkAdvances([refund("75", for: [(target, "75.01")])])
        }
        #expect(throws: AdvanceError.badAllocation) {
            try back.checkAdvances([refund("75", for: [(target, "40"), (target, "35")])])
        }
        #expect(throws: AdvanceError.badAllocation) {
            try back.checkAdvances([refund("75", for: [(target, "0")])])
        }
        try back.checkAdvances([refund("75", for: [(target, "30")])])  // part of it is fine
    }
}

@Suite("Advances in the summary: the eight cases")
struct AdvancesSummaryTests {
    let restaurants = category(nil, key: "restaurants", position: 0)
    let travel = category(nil, key: "travel", position: 1)
    let shopping = category(nil, key: "shopping", position: 2)
    var tree: CategoryTree { CategoryTree([restaurants, travel, shopping]) }

    func summary(_ blocks: [MovementBlock], in month: CalendarMonth) -> SpendingSummary {
        Summary.spending(of: blocks, in: month, categories: tree, baseCurrency: "EUR")
    }

    @Test func case1ADinnerDividedBy4CountsMyQuarter() {
        let dinner = paid("-100", .equalSplit(parts: 4), in: restaurants)
        let expense = spending([dinner], on: day(30, month: 10))
        let back = spending([refund("75", for: [(dinner, "75")], in: restaurants)], on: day(5))

        let before = summary([expense], in: october)
        let afterOctober = summary([expense, back], in: october)
        let afterNovember = summary([expense, back], in: november)

        #expect(before.totalExpenses == eur("25"))
        #expect(afterOctober.expenses.map(\.amount) == [eur("25")])
        #expect(afterOctober.totalIncome == eur("0"))
        // The 75 € that came back are not negative spending in November.
        #expect(afterNovember.expenses.isEmpty)
        #expect(afterNovember.totalExpenses == eur("0"))
        #expect(!afterOctober.isProvisional)
    }

    @Test func case1IDontKnowYetIsProvisionalUntilIClose() {
        let dinner = paid("-100", .unknown, in: restaurants)
        var closed = dinner
        closed.advance?.closedOn = day(10)
        let back = spending([refund("75", for: [(dinner, "75")], in: restaurants)], on: day(5))

        let open = summary([spending([dinner], on: day(30, month: 10))], in: october)
        let partly = summary([spending([dinner], on: day(30, month: 10)), back], in: october)
        let done = summary([spending([closed], on: day(30, month: 10)), back], in: october)

        #expect((open.totalExpenses, open.isProvisional) == (eur("100"), true))
        #expect((partly.totalExpenses, partly.isProvisional) == (eur("25"), true))
        #expect((done.totalExpenses, done.isProvisional) == (eur("25"), false))
    }

    @Test func case8OneRefundPaysBackTheHotelAndTheDinner() {
        let amsterdam = Event(id: UUID(), name: "Amsterdam", startDate: day(10, month: 10))
        var hotel = paid("-400", .equalSplit(parts: 2), in: travel)
        var dinner = paid("-60", .equalSplit(parts: 2), in: restaurants)
        hotel.eventID = amsterdam.id
        dinner.eventID = amsterdam.id
        let blocks = [
            spending([hotel], on: day(10, month: 10)),
            spending([dinner], on: day(11, month: 10)),
            spending(
                [refund("230", for: [(hotel, "200"), (dinner, "30")], in: travel)], on: day(3)),
        ]

        let trip = summary(blocks, in: october)
        let after = summary(blocks, in: november)
        let advances = Advances(blocks)

        #expect(trip.expenses.map(\.categoryID) == [travel.id, restaurants.id])
        #expect(trip.expenses.map(\.amount) == [eur("200"), eur("30")])
        #expect(after.expenses.isEmpty)
        #expect(
            advances.status(of: hotel, in: blocks[0].movement, baseCurrency: "EUR")?.state
                == .settled)
        #expect(
            advances.status(of: dinner, in: blocks[1].movement, baseCurrency: "EUR")?.state
                == .settled)
        // The trip cost me my half of both, though the refund came in November.
        let trip8 = Events.summary(
            of: amsterdam, blocks: blocks, categories: tree, baseCurrency: "EUR")
        #expect(trip8.total == eur("230"))
        #expect(trip8.expenses.map(\.amount) == [eur("200"), eur("30")])
    }

    @Test func theUnmatchedPartOfARefundCountsInItsMonth() {
        let dinner = paid("-100", .equalSplit(parts: 4), in: restaurants)
        let back = spending([refund("90", for: [(dinner, "75")], in: shopping)], on: day(5))

        let result = summary([spending([dinner], on: day(30, month: 10)), back], in: november)

        #expect(result.expenses.map(\.categoryID) == [shopping.id])
        #expect(result.totalExpenses == eur("-15"))
    }

    @Test func moreBackThanIPaidIsIncome() {
        let gift = paid("-100", in: shopping)
        let back = spending([refund("120", for: [(gift, "120")], in: shopping)], on: day(5))

        let result = summary([spending([gift], on: day(2)), back], in: november)

        #expect(result.totalExpenses == eur("0"))
        #expect(result.totalIncome == eur("20"))
    }

    @Test func aLineShowsMyShareOfWhatIPaid() throws {
        let dinner = paid("-100", .equalSplit(parts: 4), in: restaurants)
        let back = spending([refund("75", for: [(dinner, "75")], in: restaurants)], on: day(5))
        let blocks = [spending([dinner], on: day(30, month: 10)), back]

        let october = Summary.lines(
            of: blocks, in: october, categoryID: restaurants.id, categories: tree,
            baseCurrency: "EUR")
        let november = Summary.lines(
            of: blocks, in: november, categoryID: restaurants.id, categories: tree,
            baseCurrency: "EUR")

        let line = try #require(october.first)
        #expect((line.amount, line.paid, line.isProvisional) == (eur("25"), eur("100"), false))
        #expect(november.isEmpty)
    }
}
