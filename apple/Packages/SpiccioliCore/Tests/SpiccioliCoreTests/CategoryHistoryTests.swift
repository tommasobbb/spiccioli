import Foundation
import Testing

@testable import SpiccioliCore

@Suite("Category history: a category month by month, and its average")
struct CategoryHistoryTests {
    let november = CalendarMonth(containing: day(1))
    let food = category(nil, key: "food", position: 0)
    let transport = category(nil, key: "transport", position: 1)
    let fuelID = UUID()
    var fuel: Category { category(nil, parent: transport.id, key: "fuel", id: fuelID) }

    var tree: CategoryTree { CategoryTree([food, transport, fuel]) }

    func history(_ blocks: [MovementBlock], of categoryID: UUID?) -> CategoryHistory {
        Summary.history(
            of: blocks, categoryID: categoryID, endingIn: november, categories: tree,
            baseCurrency: "EUR")
    }

    @Test func showsSixMonthsOldestFirstEndingWithTheMonthLookedAt() {
        let result = history(
            [
                spending([split("-5.00", .expense, in: transport)], on: day(5, month: 1)),
                spending([split("-10.00", .expense, in: food)]),
            ], of: food.id)

        #expect(result.months.count == 6)
        #expect(result.months.first?.month == CalendarMonth(containing: day(1, month: 6)))
        #expect(result.months.last?.month == november)
        #expect(result.months.last?.amount == eur("10.00"))
        #expect(result.months.first?.amount == eur("0"))
    }

    @Test func noMonthBeforeTheFirstMovementIsShown() {
        let result = history(
            [spending([split("-10.00", .expense, in: food)], on: day(5, month: 10))], of: food.id)

        let october = CalendarMonth(containing: day(1, month: 10))
        #expect(result.months.map(\.month) == [october, november])
    }

    @Test func withNoMovementsOnlyTheMonthLookedAtIsShown() {
        let result = history([], of: food.id)

        #expect(result.months.map(\.month) == [november])
        #expect(result.months.first?.amount == eur("0"))
    }

    @Test func theAverageIsOfTheMonthsBeforeOnly() {
        let result = history(
            [
                spending([split("-100.00", .expense, in: food)], on: day(5, month: 9)),
                spending([split("-50.00", .expense, in: food)], on: day(5, month: 10)),
                spending([split("-400.00", .expense, in: food)], on: day(5)),
            ], of: food.id)

        #expect(result.average == eur("75.00"))
        #expect(result.changeFromAverage == eur("325.00"))
    }

    @Test func aMonthWithNothingInTheCategoryCountsAsZero() {
        // The first movement is in October, of another category: October counts as zero.
        let result = history(
            [
                spending([split("-20.00", .expense, in: transport)], on: day(5, month: 10)),
                spending([split("-30.00", .expense, in: food)], on: day(5)),
            ], of: food.id)

        #expect(result.average == eur("0"))
    }

    @Test func noMonthBeforeMeansNoAverage() {
        let result = history([spending([split("-30.00", .expense, in: food)])], of: food.id)

        #expect(result.average == nil)
        #expect(result.changeFromAverage == nil)
    }

    @Test func aSubcategoryHasItsOwnHistory() {
        let fuelSplit = Split(
            id: UUID(), amount: eur("-40.00"), kind: .expense, classifiedBy: .user,
            categoryID: fuelID)
        let result = history(
            [
                spending([fuelSplit]),
                spending([split("-5.00", .expense, in: transport)]),
            ], of: fuelID)

        #expect(result.months.last?.amount == eur("40.00"))
    }

    @Test func aSplitOnSeveralMonthsCountsItsPartInEach() {
        var tax = split("-120.00", .expense, in: transport)
        tax.accrual = Accrual(start: CalendarMonth(containing: day(1, month: 10)), months: 12)
        let result = history([spending([tax], on: day(5, month: 10))], of: transport.id)

        #expect(result.months.suffix(2).map(\.amount) == [eur("10.00"), eur("10.00")])
        #expect(result.average == eur("10.00"))
    }
}
