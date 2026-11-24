import Foundation
import Testing

@testable import SpiccioliCore

/// A booked movement on `date` with these splits; the amount is their sum.
func spending(
    _ splits: [Split], on date: CalendarDay = day(20), status: MovementStatus = .booked,
    base: Money? = nil, account: UUID = UUID()
) -> MovementBlock {
    let currency = splits.first?.amount.currency ?? "EUR"
    let amount = try! Money(splits.map(\.amount.amount).reduce(0, +), currency: currency)
    return MovementBlock(
        movement: Movement(
            id: UUID(), accountID: account, sourceRecordID: nil, date: date,
            bookingDate: status == .booked ? date : nil, amount: amount, originalAmount: nil,
            baseAmount: base ?? amount, counterparty: "Negozio", description: "", title: nil,
            status: status, origin: .source, review: .seen, mergedInto: nil, transferWith: nil,
            createdAt: Date(timeIntervalSince1970: 0)),
        splits: splits, splitsVersion: 1)
}

func split(_ amount: String, _ kind: SplitKind?, in category: Category?) -> Split {
    Split(
        id: UUID(), amount: eur(amount), kind: kind, classifiedBy: .user,
        categoryID: category?.id)
}

@Suite("Summary: where the money went in a month")
struct SummaryTests {
    let november = CalendarMonth(containing: day(1))
    let food = category(nil, key: "food", position: 0)
    let transport = category(nil, key: "transport", position: 1)
    let salary = category(nil, kind: .income, key: "salary")
    var fuel: Category { category(nil, parent: transport.id, key: "fuel", id: fuelID) }
    let fuelID = UUID()

    var tree: CategoryTree { CategoryTree([food, transport, fuel, salary]) }

    func summary(_ blocks: [MovementBlock]) -> SpendingSummary {
        Summary.spending(of: blocks, in: november, categories: tree, baseCurrency: "EUR")
    }

    @Test func anExpenseCountsInItsCategory() {
        let result = summary([spending([split("-30.00", .expense, in: food)])])

        #expect(result.expenses.map(\.categoryID) == [food.id])
        #expect(result.expenses.first?.amount == eur("30.00"))
        #expect(result.totalExpenses == eur("30.00"))
    }

    @Test func anExpenseWithNoCategoryHasItsOwnLine() {
        let result = summary([spending([split("-4.00", .expense, in: nil)])])

        #expect(result.expenses.map(\.categoryID) == [nil])
        #expect(result.totalExpenses == eur("4.00"))
    }

    @Test func aRefundLowersTheSpendingOfItsCategory() {
        let result = summary([
            spending([split("-50.00", .expense, in: food)]),
            spending([split("20.00", .refund, in: food)]),
        ])

        #expect(result.expenses.first?.amount == eur("30.00"))
        #expect(result.totalIncome == eur("0"))
    }

    @Test func incomeIsNotSpending() {
        let result = summary([
            spending([split("1500.00", .income, in: salary)]),
            spending([split("-30.00", .expense, in: food)]),
        ])

        #expect(result.totalIncome == eur("1500.00"))
        #expect(result.totalExpenses == eur("30.00"))
        #expect(result.net == eur("1470.00"))
        #expect(result.expenses.map(\.categoryID) == [food.id])
    }

    @Test func aTransferNeverCounts() {
        let result = summary([spending([split("-200.00", .transfer, in: nil)])])

        #expect(result.expenses.isEmpty)
        #expect(result.totalExpenses == eur("0"))
    }

    @Test func aWithdrawalCountsOnlyItsFee() {
        // Case 2: 200 € moved to Cash, 2 € of fee.
        let result = summary([withdrawal()])

        #expect(result.totalExpenses == eur("2.00"))
    }

    @Test func whatIsNotClassifiedIsCountedApart() {
        let result = summary([
            spending([split("-12.00", nil, in: nil)]),
            spending([split("5.00", nil, in: nil)]),
            spending([split("-10.00", .expense, in: food), split("-3.00", nil, in: nil)]),
        ])

        #expect(result.unclassified == eur("15.00"))
        #expect(result.unclassifiedMovements == 3)
        #expect(result.totalExpenses == eur("10.00"))
    }

    @Test func aSubcategoryAddsUpIntoItsParent() {
        let result = summary([
            spending([split("-60.00", .expense, in: fuel)]),
            spending([split("-10.00", .expense, in: transport)]),
        ])

        #expect(result.expenses.map(\.categoryID) == [transport.id])
        #expect(result.expenses.first?.amount == eur("70.00"))
        #expect(result.expenses.first?.children.map(\.categoryID) == [fuelID])
        #expect(result.expenses.first?.children.first?.amount == eur("60.00"))
    }

    @Test func theLargestSpendingComesFirst() {
        let result = summary([
            spending([split("-10.00", .expense, in: food)]),
            spending([split("-40.00", .expense, in: transport)]),
        ])

        #expect(result.expenses.map(\.categoryID) == [transport.id, food.id])
    }

    @Test func onlyTheMonthOfThePaymentCounts() {
        let result = summary([
            spending([split("-30.00", .expense, in: food)], on: day(31, month: 10)),
            spending([split("-5.00", .expense, in: food)], on: day(1, month: 12)),
        ])

        #expect(result.expenses.isEmpty)
    }

    @Test func aPendingPaymentIsAlreadySpent() {
        let result = summary([spending([split("-8.00", .expense, in: food)], status: .pending)])

        #expect(result.totalExpenses == eur("8.00"))
    }

    @Test func aMergedMovementDoesNotCountTwice() {
        var typedByHand = spending([split("-5.00", .expense, in: food)])
        typedByHand.movement.mergedInto = UUID()

        #expect(summary([typedByHand]).expenses.isEmpty)
    }

    @Test func anotherCurrencyCountsInTheBaseCurrency() {
        // 50 $ on a dollar account, worth 46.20 € the day it was paid; split 30 + 20.
        let usd = { (amount: String) in try! Money(parsing: amount, currency: "USD") }
        let dinner = spending(
            [
                Split(
                    id: UUID(), amount: usd("-30.00"), kind: .expense, classifiedBy: .user,
                    categoryID: food.id),
                Split(
                    id: UUID(), amount: usd("-20.00"), kind: .expense, classifiedBy: .user,
                    categoryID: transport.id),
            ], base: eur("-46.20"))

        let result = summary([dinner])

        #expect(result.totalExpenses == eur("46.20"))
        #expect(result.expenses.first { $0.categoryID == food.id }?.amount == eur("27.72"))
    }

    @Test func theLinesOfACategoryShowWhatCountsThere() throws {
        let atm = withdrawal()
        let petrol = spending([split("-60.00", .expense, in: fuel)])
        let pizza = spending([split("-20.00", .expense, in: food)])

        let transportLines = Summary.lines(
            of: [atm, petrol, pizza], in: november, categoryID: transport.id, categories: tree,
            baseCurrency: "EUR")
        let noCategory = Summary.lines(
            of: [atm, petrol, pizza], in: november, categoryID: nil, categories: tree,
            baseCurrency: "EUR")

        #expect(transportLines.map(\.id) == [petrol.id])
        #expect(noCategory.map(\.id) == [atm.id])
        #expect(noCategory.first?.amount == eur("2.00"))
    }

    @Test func aWeekCountsOnlyMondayToSunday() {
        // 16–22 November 2026: Sunday the 22nd counts, Monday the 23rd is the next week.
        let week = CalendarWeek(containing: day(18))
        let blocks = [
            spending([split("-10.00", .expense, in: food)], on: day(15)),
            spending([split("-20.00", .expense, in: food)], on: day(16)),
            spending([split("-30.00", .expense, in: transport)], on: day(22)),
            spending([split("-40.00", .expense, in: food)], on: day(23)),
        ]

        let result = Summary.spending(
            of: blocks, during: week.days, categories: tree, baseCurrency: "EUR")

        #expect(result.totalExpenses == eur("50.00"))
        #expect(result.expenses.map(\.categoryID) == [transport.id, food.id])
        #expect(result.days == week.days)
    }
}

@Suite("Summary: cash I don't follow")
struct UntrackedCashSummaryTests {
    let november = CalendarMonth(containing: day(1))
    let food = category(nil, key: "food", position: 0)
    let gifts = category(nil, key: "gifts", position: 1)
    let cash = UUID()
    let bank = UUID()

    var tree: CategoryTree { CategoryTree([food, gifts]) }

    func summary(_ blocks: [MovementBlock], untracked: Bool = true) -> SpendingSummary {
        Summary.spending(
            of: blocks, in: november, categories: tree, baseCurrency: "EUR",
            untrackedCash: untracked ? [cash] : [])
    }

    /// Money moving between the bank and the cash: the bank half points at the cash, the
    /// generated half on the cash points back at the bank.
    func transfer(_ amount: String, on date: CalendarDay = day(20)) -> [MovementBlock] {
        let opposite = (-Decimal(string: amount)!).description
        return [
            spending(
                [
                    Split(
                        id: UUID(), amount: eur(amount), kind: .transfer, classifiedBy: .user,
                        transferAccountID: cash)
                ], on: date, account: bank),
            spending(
                [
                    Split(
                        id: UUID(), amount: eur(opposite), kind: .transfer, classifiedBy: .user,
                        transferAccountID: bank)
                ], on: date, account: cash),
        ]
    }

    @Test func aWithdrawalIsSpentWhenIWithdrawIt() {
        let result = summary(transfer("-100.00"))

        #expect(result.cash == eur("100.00"))
        #expect(result.totalExpenses == eur("100.00"))
        #expect(result.net == eur("-100.00"))
        #expect(result.expenses.isEmpty)
    }

    @Test func aDepositBackLowersIt() {
        let result = summary(transfer("-100.00") + transfer("40.00", on: day(25)))

        #expect(result.cash == eur("60.00"))
        #expect(result.totalExpenses == eur("60.00"))
    }

    @Test func anExpenseTypedOnTheCashDoesNotCountTwice() {
        let result = summary(
            transfer("-100.00") + [
                spending([split("-15.00", .expense, in: food)], account: cash),
                spending([split("-5.00", nil, in: nil)], account: cash),
            ])

        #expect(result.totalExpenses == eur("100.00"))
        #expect(result.expenses.isEmpty)
        #expect(result.unclassifiedMovements == 0)
    }

    @Test func aRefundInCashCountsAsAlways() {
        let result = summary([
            spending([split("-50.00", .expense, in: gifts)], account: bank),
            spending([split("25.00", .refund, in: gifts)], account: cash),
        ])

        #expect(result.expenses.first?.amount == eur("25.00"))
        #expect(result.cash == eur("0"))
    }

    @Test func cashIFollowCountsAsBefore() {
        let result = summary(
            transfer("-100.00") + [spending([split("-15.00", .expense, in: food)], account: cash)],
            untracked: false)

        #expect(result.cash == eur("0"))
        #expect(result.totalExpenses == eur("15.00"))
        #expect(result.expenses.map(\.categoryID) == [food.id])
    }

    @Test func theCashLineShowsTheWithdrawalsAndTheCategoriesSkipTheCash() {
        let blocks =
            transfer("-100.00", on: day(10)) + transfer("30.00", on: day(12)) + [
                spending([split("-15.00", .expense, in: food)], account: cash),
                spending([split("-20.00", .expense, in: food)], account: bank),
            ]

        let cashLines = Summary.cashLines(
            of: blocks, in: november, untrackedCash: [cash], baseCurrency: "EUR")
        let foodLines = Summary.lines(
            of: blocks, in: november, categoryID: food.id, categories: tree,
            baseCurrency: "EUR", untrackedCash: [cash])

        #expect(cashLines.map(\.amount) == [eur("-30.00"), eur("100.00")])
        #expect(cashLines.allSatisfy { $0.block.movement.accountID == bank })
        #expect(foodLines.map(\.amount) == [eur("20.00")])
    }
}

@Suite("Calendar month")
struct CalendarMonthTests {
    @Test func theYearTurnsAround() {
        let december = CalendarMonth(containing: day(15, month: 12))

        #expect(
            december.next
                == CalendarMonth(containing: try! CalendarDay(year: 2027, month: 1, day: 1)))
        #expect(december.next.previous == december)
        #expect(CalendarMonth(containing: day(1, month: 1)).previous.month == 12)
    }

    @Test func aMonthContainsOnlyItsDays() {
        let november = CalendarMonth(containing: day(20))

        #expect(november.contains(day(1)))
        #expect(november.contains(day(30)))
        #expect(!november.contains(day(1, month: 12)))
        #expect(!november.contains(try! CalendarDay(year: 2025, month: 11, day: 20)))
    }

}
