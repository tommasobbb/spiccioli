import Foundation
import Testing

@testable import SpiccioliCore

func month(_ month: Int, year: Int = 2026) -> CalendarMonth {
    CalendarMonth(containing: try! CalendarDay(year: year, month: month, day: 1))
}

@Suite("Accrual: the months a split counts in")
struct AccrualTests {
    let carTax = Accrual(start: month(3), months: 12)

    @Test func itEndsElevenMonthsAfterItStarts() {
        #expect(carTax.end == month(2, year: 2027))
    }

    @Test(arguments: [(month(3), 0), (month(12), 9), (month(2, year: 2027), 11)])
    func itKnowsWhichOfItsMonthsAMonthIs(month: CalendarMonth, index: Int) {
        #expect(carTax.index(of: month) == index)
    }

    @Test(arguments: [month(2), month(3, year: 2027)])
    func aMonthOutsideIsNoneOfItsMonths(month: CalendarMonth) {
        #expect(carTax.index(of: month) == nil)
        #expect(carTax.part(of: -145.37, in: month) == nil)
    }

    @Test func theCentsLeftOverGoOnTheFirstMonths() {
        let parts = (0..<12).map { carTax.part(of: -145.37, in: month(3).adding(months: $0))! }

        #expect(parts.prefix(5).allSatisfy { $0 == Decimal(string: "-12.12")! })
        #expect(parts.suffix(7).allSatisfy { $0 == Decimal(string: "-12.11")! })
        #expect(parts.reduce(0, +) == Decimal(string: "-145.37")!)
    }

    @Test func anIncomeIsSpreadTheSameWay() {
        let bonus = Accrual(start: month(1), months: 3)

        #expect(bonus.part(of: 100, in: month(1)) == Decimal(string: "33.34")!)
        #expect(bonus.part(of: 100, in: month(3)) == Decimal(string: "33.33")!)
    }

    @Test func monthsAddAcrossYears() {
        #expect(month(11).adding(months: 3) == month(2, year: 2027))
        #expect(month(1).adding(months: -1) == month(12, year: 2025))
        #expect(month(2, year: 2027).months(since: month(3)) == 11)
    }
}

@Suite("Summary: a split that counts on several months")
struct AccrualSummaryTests {
    let car = category(nil, key: "car", position: 0)
    let salary = category(nil, kind: .income, key: "salary")
    var tree: CategoryTree { CategoryTree([car, salary]) }

    func carTax(from start: CalendarMonth = month(3), paid: CalendarDay = day(15, month: 3))
        -> MovementBlock
    {
        var tax = split("-145.37", .expense, in: car)
        tax.accrual = Accrual(start: start, months: 12)
        return spending([tax], on: paid)
    }

    func summary(_ blocks: [MovementBlock], in month: CalendarMonth) -> SpendingSummary {
        Summary.spending(of: blocks, in: month, categories: tree, baseCurrency: "EUR")
    }

    /// Data model, case 6: 145,37 € paid on 15 March counts on twelve months in the statistics,
    /// the cents left over on the first ones; the movement stays one, on its day.
    @Test func caseSixTheCarTaxCountsOnTwelveMonths() {
        let blocks = [carTax()]
        let months = (0..<12).map { month(3).adding(months: $0) }

        let spent = months.map { summary(blocks, in: $0).totalExpenses }

        #expect(spent.prefix(5).allSatisfy { $0 == eur("12.12") })
        #expect(spent.suffix(7).allSatisfy { $0 == eur("12.11") })
        #expect(spent.map(\.amount).reduce(0, +) == Decimal(string: "145.37")!)
        #expect(summary(blocks, in: month(3)).expenses.map(\.categoryID) == [car.id])
        #expect(summary(blocks, in: month(2)).totalExpenses == eur("0"))
        #expect(summary(blocks, in: month(3, year: 2027)).totalExpenses == eur("0"))
    }

    @Test func thePeriodMayStartBeforeThePayment() {
        let blocks = [carTax(from: month(1), paid: day(15, month: 3))]

        #expect(summary(blocks, in: month(1)).totalExpenses == eur("12.12"))
        #expect(summary(blocks, in: month(12, year: 2025)).totalExpenses == eur("0"))
        #expect(summary(blocks, in: month(12)).totalExpenses == eur("12.11"))
    }

    @Test func aWeekCountsItWholeOnItsPaymentDay() {
        let week = CalendarWeek(containing: day(15, month: 3))

        let result = Summary.spending(
            of: [carTax()], during: week.days, categories: tree, baseCurrency: "EUR")

        #expect(result.totalExpenses == eur("145.37"))
    }

    @Test func aRefundMatchedToItLowersEveryMonth() {
        let tax = carTax()
        var refund = split("72.69", .refund, in: car)
        refund.allocations = [
            RefundAllocation(expenseSplitID: tax.splits[0].id, amount: eur("72.69"))
        ]
        let blocks = [tax, spending([refund], on: day(2, month: 4))]

        #expect(summary(blocks, in: month(3)).totalExpenses == eur("6.06"))
        #expect(summary(blocks, in: month(2, year: 2027)).totalExpenses == eur("6.05"))
    }

    @Test func anIncomeOnSeveralMonthsCountsItsPart() {
        var bonus = split("1200.00", .income, in: salary)
        bonus.accrual = Accrual(start: month(1), months: 12)
        let blocks = [spending([bonus], on: day(20, month: 12))]

        #expect(summary(blocks, in: month(5)).totalIncome == eur("100.00"))
        #expect(summary(blocks, in: month(12)).totalIncome == eur("100.00"))
    }

    @Test func itsLineSaysWhichMonthItIsAndWhatItWas() {
        let lines = Summary.lines(
            of: [carTax()], in: month(5), categoryID: car.id, categories: tree,
            baseCurrency: "EUR")

        #expect(lines.map(\.amount) == [eur("12.12")])
        #expect(lines.map(\.paid) == [eur("145.37")])
        #expect(lines.map(\.accrual) == [AccrualMonth(number: 3, of: 12)])
    }

    @Test func aTransferLosesTheAccrualWhenIEditIt() throws {
        let block = carTax()
        var piece = block.splits[0]
        piece.kind = .transfer
        piece.categoryID = nil

        let edited = try block.edited([piece], categories: tree)

        #expect(edited[0].accrual == nil)
    }

    @Test func settingOnlyTheAccrualMakesTheSplitMine() throws {
        var automatic = split("-145.37", .expense, in: car)
        automatic.classifiedBy = .auto
        let block = spending([automatic], on: day(15, month: 3))
        var piece = automatic
        piece.accrual = Accrual(start: month(3), months: 12)

        let edited = try block.edited([piece], categories: tree)

        #expect(edited[0].accrual == piece.accrual)
        #expect(edited[0].classifiedBy == .user)
    }

    @Test func anEventCountsItWhole() {
        let trip = Event(id: UUID(), name: "Patente", startDate: nil, endDate: nil)
        var tax = carTax()
        tax.splits[0].eventID = trip.id

        let result = Events.summary(
            of: trip, blocks: [tax], categories: tree, baseCurrency: "EUR")

        #expect(result.total == eur("145.37"))
    }
}
