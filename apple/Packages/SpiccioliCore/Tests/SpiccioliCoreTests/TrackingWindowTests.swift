import Foundation
import Testing

@testable import SpiccioliCore

/// From 1 December 2026.
let december1 = day(1, month: 12)
let fromDecember = TrackingWindow(start: december1)

@Suite("TrackingWindow: the first payment day the app shows")
struct TrackingWindowTests {
    @Test func theStartDayIsTrackedTheDayBeforeIsNot() {
        #expect(fromDecember.isTracked(december1))
        #expect(!fromDecember.isTracked(day(30)))
        #expect(fromDecember.isTracked(day(2, month: 12)))
    }

    @Test func withNoStartEverythingIsTracked() {
        #expect(TrackingWindow.always.isTracked(day(1, month: 1)))
        #expect(TrackingWindow.always.shown([spending([], on: day(1))]).count == 1)
    }

    @Test func aPendingPaymentCountsByItsPaymentDay() {
        let pending = spending(
            [split("-8.00", .expense, in: nil)], on: day(30), status: .pending)

        #expect(fromDecember.shown([pending]).isEmpty)
    }

    @Test func onlyMovementsFromTheStartAreShownInTheirOrder() {
        let late = spending([], on: day(5, month: 12))
        let old = spending([], on: day(20))
        let first = spending([], on: december1)

        #expect(fromDecember.shown([late, old, first]).map(\.id) == [late.id, first.id])
    }

    @Test func theHiddenCountLeavesOutMergedMovements() {
        var merged = spending([], on: day(10))
        merged.movement.mergedInto = UUID()
        let blocks = [spending([], on: day(20)), merged, spending([], on: december1)]

        #expect(fromDecember.hiddenCount(in: blocks) == 1)
        #expect(TrackingWindow.always.hiddenCount(in: blocks) == 0)
    }

    @Test func aSuggestionWithOneTrackedHalfIsShown() {
        let november = spending([split("-30.00", .expense, in: nil)], on: day(28))
        let december = spending([split("30.00", .refund, in: nil)], on: day(3, month: 12))
        let old = spending([], on: day(10))
        let refund = Suggestion(.refund, december.id, november.splits[0].id)
        let merge = Suggestion(.merge, old.id, november.id)

        let shown = fromDecember.shown([refund, merge], in: [november, december, old])

        #expect(shown == [refund])
    }
}

@Suite("Summary with a tracking start")
struct TrackedSummaryTests {
    let december = CalendarMonth(containing: december1)
    let food = category(nil, key: "food", position: 0)
    var tree: CategoryTree { CategoryTree([food]) }

    func summary(
        _ blocks: [MovementBlock], in month: CalendarMonth? = nil, untrackedCash: Set<UUID> = []
    ) -> SpendingSummary {
        Summary.spending(
            of: blocks, in: month ?? december, categories: tree, baseCurrency: "EUR",
            untrackedCash: untrackedCash, window: fromDecember)
    }

    /// A November dinner for two (my share 30 €) and Marco's 30 € back in December.
    func dinnerPaidBack() -> [MovementBlock] {
        let dinner = Split(
            id: UUID(), amount: eur("-60.00"), kind: .expense, classifiedBy: .user,
            categoryID: food.id, advance: Advance(mode: .equalSplit(parts: 2)))
        let back = Split(
            id: UUID(), amount: eur("30.00"), kind: .refund, classifiedBy: .user,
            categoryID: food.id,
            allocations: [RefundAllocation(expenseSplitID: dinner.id, amount: eur("30.00"))])
        return [
            spending([dinner], on: day(28)), spending([back], on: day(3, month: 12)),
        ]
    }

    @Test func aDecemberRefundOfANovemberExpenseCountsNothingInDecember() {
        let result = summary(dinnerPaidBack())

        #expect(result.totalExpenses == eur("0"))
        #expect(result.totalIncome == eur("0"))
        #expect(result.expenses.isEmpty)
        let lines = Summary.lines(
            of: dinnerPaidBack(), in: december, categoryID: food.id, categories: tree,
            baseCurrency: "EUR", window: fromDecember)
        #expect(lines.isEmpty)
    }

    @Test func aMovementBeforeTheStartDoesNotCountInItsMonth() {
        let blocks = [
            spending([split("-10.00", .expense, in: food)], on: day(30)),
            spending([split("-5.00", nil, in: nil)], on: day(29)),
        ]

        let november = summary(blocks, in: CalendarMonth(containing: day(1)))

        #expect(november.totalExpenses == eur("0"))
        #expect(november.unclassifiedMovements == 0)
    }

    @Test func aPaymentBeforeTheStartSpreadOnSeveralMonthsDoesNotCountAfterIt() {
        var tax = split("-120.00", .expense, in: food)
        tax.accrual = Accrual(start: month(11), months: 12)

        let result = summary([spending([tax], on: day(15))])

        #expect(result.totalExpenses == eur("0"))
    }

    @Test func aCashWithdrawalBeforeTheStartIsNotOnTheCashLine() {
        let cash = UUID()
        let withdrawal = Split(
            id: UUID(), amount: eur("-100.00"), kind: .transfer, classifiedBy: .user,
            transferAccountID: cash)
        let blocks = [
            spending([withdrawal], on: day(30)),
            spending([withdrawal], on: day(2, month: 12)),
        ]

        #expect(summary(blocks, untrackedCash: [cash]).cash == eur("100.00"))
        let lines = Summary.cashLines(
            of: blocks, in: december, untrackedCash: [cash], baseCurrency: "EUR",
            window: fromDecember)
        #expect(lines.count == 1)
    }

    @Test func theHistoryStartsAtTheFirstMonthShown() {
        let blocks = [
            spending([split("-10.00", .expense, in: food)], on: day(5, month: 9)),
            spending([split("-20.00", .expense, in: food)], on: day(5, month: 12)),
        ]

        let result = Summary.history(
            of: blocks, categoryID: food.id, endingIn: month(1, year: 2027), categories: tree,
            baseCurrency: "EUR", window: fromDecember)

        #expect(result.months.map(\.month) == [december, month(1, year: 2027)])
        #expect(result.months.first?.amount == eur("20.00"))
    }

    @Test func anEventCountsOnlyWhatIsPaidFromTheStart() {
        let trip = Event(id: UUID(), name: "Natale")
        func expense(_ amount: String) -> Split {
            Split(
                id: UUID(), amount: eur(amount), kind: .expense, classifiedBy: .user,
                categoryID: food.id, eventID: trip.id)
        }
        let blocks = [
            spending([expense("-40.00")], on: day(28)),
            spending([expense("-15.00")], on: day(2, month: 12)),
        ]

        let result = Events.summary(
            of: trip, blocks: blocks, categories: tree, baseCurrency: "EUR",
            window: fromDecember)

        #expect(result.total == eur("15.00"))
        #expect(result.lines.count == 1)
    }
}
