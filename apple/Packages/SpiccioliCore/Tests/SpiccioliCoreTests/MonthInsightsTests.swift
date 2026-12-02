import Foundation
import Testing

@testable import SpiccioliCore

@Suite("Month insights: days, months, largest expenses, merchants")
struct MonthInsightsTests {
    let november = CalendarMonth(containing: day(1))
    let food = category(nil, key: "food", position: 0)
    let transport = category(nil, key: "transport", position: 1)
    let salary = category(nil, kind: .income, key: "salary")
    let cash = UUID()
    let bank = UUID()

    var tree: CategoryTree { CategoryTree([food, transport, salary]) }

    func days(
        _ blocks: [MovementBlock], in month: CalendarMonth? = nil,
        window: TrackingWindow = .always
    ) -> MonthDays {
        Summary.days(
            of: blocks, in: month ?? november, categories: tree, baseCurrency: "EUR",
            untrackedCash: [cash], window: window)
    }

    func total(_ blocks: [MovementBlock], in month: CalendarMonth? = nil) -> Money {
        Summary.spending(
            of: blocks, in: month ?? november, categories: tree, baseCurrency: "EUR",
            untrackedCash: [cash]
        ).totalExpenses
    }

    func named(_ name: String, _ amount: String, on date: CalendarDay = day(20)) -> MovementBlock {
        var block = spending([split(amount, .expense, in: food)], on: date)
        block.movement.title = name
        return block
    }

    /// A 202 € withdrawal into cash I don't follow: 200 of cash, 2 of fee.
    func withdrawal(on date: CalendarDay) -> MovementBlock {
        spending(
            [
                Split(
                    id: UUID(), amount: eur("-200.00"), kind: .transfer, classifiedBy: .user,
                    transferAccountID: cash),
                split("-2.00", .expense, in: food),
            ], on: date, account: bank)
    }

    /// The car tax: 120 € paid in March, over 12 months.
    var carTax: MovementBlock {
        var tax = split("-120.00", .expense, in: transport)
        tax.accrual = Accrual(
            start: CalendarMonth(containing: day(1, month: 3)), months: 12)
        return spending([tax], on: day(10, month: 3))
    }

    // MARK: Days

    @Test func everyDayIsThereAndWhatIsSpentIsOnItsDay() {
        let result = days([
            spending([split("-10.00", .expense, in: food)], on: day(3)),
            spending([split("-5.00", .expense, in: food)], on: day(3)),
            spending([split("-7.00", .expense, in: transport)], on: day(30)),
        ])

        #expect(result.days.count == 30)
        #expect(result[day(3)]?.amount == eur("15.00"))
        #expect(result[day(3)]?.lines.count == 2)
        #expect(result[day(4)]?.amount == eur("0"))
        #expect(result[day(30)]?.amount == eur("7.00"))
    }

    @Test func theDaysAddUpToTheMonthsTotal() {
        let blocks = [
            spending([split("-10.00", .expense, in: food)], on: day(3)),
            spending([split("30.00", .refund, in: food)], on: day(4)),
            spending([split("1000.00", .income, in: salary)], on: day(5)),
            spending([split("-9.00", nil, in: nil)], on: day(6)),
            spending([split("-15.00", .expense, in: food)], on: day(7), account: cash),
            spending([split("-50.00", .expense, in: food)], on: day(1, month: 10)),
            withdrawal(on: day(8)), carTax,
        ]

        let result = days(blocks)

        #expect(result.running.last == total(blocks))
        #expect(result.running.last == eur("192.00"))  // 10 - 30 + 202 + 10 of tax
    }

    @Test func anAdvanceCountsMyShareOnItsDay() {
        let dinner = Split(
            id: UUID(), amount: eur("-100.00"), kind: .expense, classifiedBy: .user,
            categoryID: food.id, advance: Advance(mode: .equalSplit(parts: 4), closedOn: nil))
        let blocks = [spending([dinner], on: day(12))]

        #expect(days(blocks)[day(12)]?.amount == total(blocks))
    }

    @Test func aPartOfAPaymentOfAnotherMonthIsOnTheFirst() {
        let result = days([carTax])

        #expect(result[day(1)]?.amount == eur("10.00"))
        #expect(result[day(1)]?.lines.first?.accrual?.number == 9)
    }

    @Test func aWithdrawalAndItsFeeAreOneLine() throws {
        let result = days([withdrawal(on: day(8))])

        let line = try #require(result[day(8)]?.lines.first)
        #expect(result[day(8)]?.lines.count == 1)
        #expect(line.amount == eur("202.00"))
        #expect(line.paid == eur("202.00"))
    }

    @Test func thePaceIsASumThroughEachDay() {
        let result = days([
            spending([split("-10.00", .expense, in: food)], on: day(2)),
            spending([split("-5.00", .expense, in: food)], on: day(4)),
        ])

        #expect(
            result.running.prefix(4) == [eur("0"), eur("10.00"), eur("10.00"), eur("15.00")])
        #expect(result.spent(throughDay: 3) == eur("10.00"))
    }

    @Test func theSameDayOfAShorterMonthIsAllOfIt() {
        let february = CalendarMonth(containing: day(1, month: 2))
        let result = days(
            [spending([split("-10.00", .expense, in: food)], on: day(28, month: 2))], in: february)

        #expect(result.days.count == 28)
        #expect(result.spent(throughDay: 31) == eur("10.00"))
        #expect(result.spent(throughDay: 27) == eur("0"))
    }

    @Test func beforeTheTrackingStartNothingCounts() {
        let result = days(
            [spending([split("-10.00", .expense, in: food)], on: day(3))],
            window: TrackingWindow(start: day(4)))

        #expect(result.running.last == eur("0"))
    }

    // MARK: Months

    @Test func eachMonthHasItsSpendingIncomeAndRest() {
        let result = Summary.months(
            of: [
                spending([split("-40.00", .expense, in: food)], on: day(5, month: 10)),
                spending([split("100.00", .income, in: salary)], on: day(6)),
                spending([split("-30.00", .expense, in: food)], on: day(7)),
            ], endingIn: november, months: 12, categories: tree, baseCurrency: "EUR")

        #expect(result.map(\.month) == [november.previous, november])  // not before the first one
        #expect(result.map(\.expenses) == [eur("40.00"), eur("30.00")])
        #expect(result.map(\.income) == [eur("0"), eur("100.00")])
        #expect(result.map(\.net) == [eur("-40.00"), eur("70.00")])
    }

    // MARK: Largest and merchants

    @Test func theLargestExpensesComeFirstWithoutRefundsCashAndOtherMonths() {
        let result = Summary.largest(
            2,
            of: [
                named("Bar", "-3.00"), named("Affitto", "-700.00"), named("Spesa", "-80.00"),
                named("Ottobre", "-900.00", on: day(3, month: 10)), withdrawal(on: day(8)),
                spending([split("500.00", .refund, in: food)]),
            ], in: november, categories: tree, baseCurrency: "EUR", untrackedCash: [cash])

        #expect(result.map(\.block.movement.title) == ["Affitto", "Spesa"])
    }

    @Test func aPlaceIsOneWhateverItsCaseAndAccents() {
        let result = Summary.merchants(
            of: [
                named("Caffè Roma", "-2.00", on: day(3)), named("CAFFE ROMA", "-3.00", on: day(9)),
                named("Esselunga", "-40.00"),
            ], in: november, categories: tree, baseCurrency: "EUR")

        #expect(result.map(\.name) == ["Esselunga", "CAFFE ROMA"])  // as the newest writes it
        #expect(result.last?.amount == eur("5.00"))
        #expect(result.last?.lines.count == 2)
    }

    @Test func aPlaceThatOnlyGaveMoneyBackIsNotThere() {
        var refund = spending([split("30.00", .refund, in: food)])
        refund.movement.title = "Zalando"

        let result = Summary.merchants(
            of: [refund], in: november, categories: tree, baseCurrency: "EUR")

        #expect(result.isEmpty)
    }
}
