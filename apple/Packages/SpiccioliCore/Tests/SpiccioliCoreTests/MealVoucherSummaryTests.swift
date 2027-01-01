import Foundation
import Testing

@testable import SpiccioliCore

private let november = CalendarMonth(containing: day(1))
private let december = CalendarMonth(containing: day(1, month: 12))

@Suite("Summary: meal vouchers apart from real money")
struct MealVoucherSummaryTests {
    let food = category(nil, key: "food", position: 0)
    let transport = category(nil, key: "transport", position: 1)
    let salary = category(nil, kind: .income, key: "salary")
    let topUps = category(nil, kind: .income, key: "meal_vouchers")
    var lunch: Category { category(nil, parent: food.id, key: "lunch", id: lunchID) }
    let lunchID = UUID()
    let vouchers = UUID()
    let bank = UUID()

    var tree: CategoryTree { CategoryTree([food, lunch, transport, salary, topUps]) }

    func summary(_ blocks: [MovementBlock], in month: CalendarMonth = november)
        -> SpendingSummary
    {
        Summary.spending(
            of: blocks, in: month, categories: tree, baseCurrency: "EUR",
            mealVouchers: [vouchers])
    }

    @Test func withNoVouchersNothingChanges() {
        let result = summary([
            spending([split("-30.00", .expense, in: food)], account: bank),
            spending([split("100.00", .income, in: salary)], account: bank),
        ])

        #expect(result.totalExpenses == eur("30.00"))
        #expect(result.voucherExpenses == eur("0"))
        #expect(result.voucherIncome == eur("0"))
        #expect(result.net == eur("70.00"))
        #expect(!result.hasVouchers)
        #expect(result.expenses.map(\.vouchers) == [eur("0")])
    }

    @Test func aLunchPaidWithVouchersIsSpentButLeavesTheRealMoneyAlone() {
        let result = summary([spending([split("-8.00", .expense, in: lunch)], account: vouchers)])

        #expect(result.totalExpenses == eur("8.00"))
        #expect(result.voucherExpenses == eur("8.00"))
        #expect(result.net == eur("0"))
        #expect(result.hasVouchers)
    }

    /// Data model, case 5: one payment, two movements, one per account.
    @Test func aMixedPaymentIsSplitByAccountInEveryTotal() {
        let result = summary([
            spending([split("-8.00", .expense, in: lunch)], account: vouchers),
            spending([split("-4.50", .expense, in: lunch)], account: bank),
            spending([split("-20.00", .expense, in: food)], account: bank),
            spending([split("-2.00", .expense, in: transport)], account: bank),
        ])

        #expect(result.totalExpenses == eur("34.50"))
        #expect(result.voucherExpenses == eur("8.00"))
        #expect(result.net == eur("-26.50"))
        #expect(result.expenses.map(\.amount) == [eur("32.50"), eur("2.00")])
        #expect(result.expenses.map(\.vouchers) == [eur("8.00"), eur("0")])
        let lunches = result.total(of: lunchID)
        #expect(lunches?.amount == eur("12.50"))
        #expect(lunches?.vouchers == eur("8.00"))
    }

    @Test func aTopUpIsIncomeButIsNotWhatIsLeft() {
        let result = summary([
            spending([split("1500.00", .income, in: salary)], account: bank),
            spending([split("140.00", .income, in: topUps)], account: vouchers),
            spending([split("-80.00", .expense, in: lunch)], account: vouchers),
            spending([split("-820.00", .expense, in: food)], account: bank),
        ])

        #expect(result.totalIncome == eur("1640.00"))
        #expect(result.voucherIncome == eur("140.00"))
        #expect(result.totalExpenses == eur("900.00"))
        #expect(result.voucherExpenses == eur("80.00"))
        #expect(result.net == eur("680.00"))
    }

    /// The account of the expense decides, not the income category: a top-up typed with that
    /// category on the bank account is real money (vouchers paid in the salary).
    @Test func theAccountDecidesNotTheCategory() {
        let result = summary([spending([split("140.00", .income, in: topUps)], account: bank)])

        #expect(result.voucherIncome == eur("0"))
        #expect(result.net == eur("140.00"))
    }

    /// 16 € of vouchers for two, the friend sends 8 € of real money: my lunch cost 8 €, all
    /// vouchers, and the 8 € received are not left over.
    @Test func mySharePaidWithVouchersStaysVouchersWhenAFriendPaysMeBack() {
        var lunch = split("-16.00", .expense, in: food)
        lunch.advance = Advance(mode: .equalSplit(parts: 2))
        var back = split("8.00", .refund, in: food)
        back.allocations = [RefundAllocation(expenseSplitID: lunch.id, amount: eur("8.00"))]

        let result = summary([
            spending([lunch], account: vouchers), spending([back], account: bank),
        ])

        #expect(result.totalExpenses == eur("8.00"))
        #expect(result.voucherExpenses == eur("8.00"))
        #expect(result.net == eur("0"))
    }

    @Test func aRefundMatchedToNothingCountsWhereItCameBack() {
        let paid = spending([split("-20.00", .expense, in: food)], account: vouchers)

        let onVouchers = summary([
            paid, spending([split("5.00", .refund, in: food)], account: vouchers),
        ])
        let onTheBank = summary([
            paid, spending([split("5.00", .refund, in: food)], account: bank),
        ])

        #expect(onVouchers.totalExpenses == eur("15.00"))
        #expect(onVouchers.voucherExpenses == eur("15.00"))
        #expect(onVouchers.net == eur("0"))
        #expect(onTheBank.totalExpenses == eur("15.00"))
        #expect(onTheBank.voucherExpenses == eur("20.00"))
        #expect(onTheBank.net == eur("5.00"))
    }

    /// More came back than I paid: the excess is income, on the expense's account too.
    @Test func whatCameBackInExcessFollowsTheExpense() {
        let lunch = split("-10.00", .expense, in: food)
        var back = split("12.00", .refund, in: food)
        back.allocations = [RefundAllocation(expenseSplitID: lunch.id, amount: eur("12.00"))]

        let result = summary([
            spending([lunch], account: vouchers), spending([back], account: vouchers),
        ])

        #expect(result.totalIncome == eur("2.00"))
        #expect(result.voucherIncome == eur("2.00"))
        #expect(result.net == eur("0"))
    }

    @Test func aCostOnSeveralMonthsCountsItsPartOfVouchersInEach() {
        var groceries = split("-100.00", .expense, in: food)
        groceries.accrual = Accrual(start: november, months: 3)
        let blocks = [
            spending([groceries], account: vouchers),
            spending([split("-10.00", .expense, in: food)], account: bank),
        ]

        let first = summary(blocks)
        let second = summary(blocks, in: december)

        #expect(first.totalExpenses == eur("43.34"))
        #expect(first.voucherExpenses == eur("33.34"))
        #expect(first.net == eur("-10.00"))
        #expect(second.totalExpenses == eur("33.33"))
        #expect(second.voucherExpenses == eur("33.33"))
        #expect(second.net == eur("0"))
    }

    /// Cash I don't follow is real money: a withdrawal lowers what is left, as before.
    @Test func aWithdrawalIsRealMoney() {
        let cash = UUID()
        let withdrawal = Split(
            id: UUID(), amount: eur("-50.00"), kind: .transfer, classifiedBy: .user,
            transferAccountID: cash)

        let result = Summary.spending(
            of: [
                spending([withdrawal], account: bank),
                spending([split("-8.00", .expense, in: lunch)], account: vouchers),
            ], in: november, categories: tree, baseCurrency: "EUR", untrackedCash: [cash],
            mealVouchers: [vouchers])

        #expect(result.totalExpenses == eur("58.00"))
        #expect(result.voucherExpenses == eur("8.00"))
        #expect(result.net == eur("-50.00"))
    }

    @Test func theMonthsSideBySideCountTheSame() {
        let blocks = [
            spending([split("-8.00", .expense, in: lunch)], account: vouchers),
            spending([split("-10.00", .expense, in: food)], on: day(3, month: 12), account: bank),
            spending(
                [split("140.00", .income, in: topUps)], on: day(4, month: 12), account: vouchers),
        ]

        let months = Summary.months(
            of: blocks, endingIn: december, categories: tree, baseCurrency: "EUR",
            mealVouchers: [vouchers])

        #expect(months.map(\.expenses) == [eur("8.00"), eur("10.00")])
        #expect(months.map(\.voucherExpenses) == [eur("8.00"), eur("0")])
        #expect(months.map(\.income) == [eur("0"), eur("140.00")])
        #expect(months.map(\.voucherIncome) == [eur("0"), eur("140.00")])
        #expect(months.map(\.net) == [eur("0"), eur("-10.00")])
    }

    /// The week finds the voucher accounts on its own, by their type: typed by hand or Satispay's.
    @Test func theWeekSaysHowMuchWasVouchers() throws {
        let accounts = [
            Account(
                id: vouchers, connectionID: nil, name: "Buoni", type: .mealVouchers,
                feed: .manual, currency: "EUR"),
            Account(
                id: bank, connectionID: nil, name: "Banca", type: .current, feed: .bank,
                currency: "EUR"),
        ]

        let steps = WeekReview.steps(
            of: [
                spending([split("-8.00", .expense, in: lunch)], on: day(17), account: vouchers),
                spending([split("-10.00", .expense, in: food)], on: day(18), account: bank),
            ], suggestions: [], accounts: accounts, week: CalendarWeek(containing: day(18)),
            categories: tree, baseCurrency: "EUR")

        let week = try #require(
            steps.compactMap { step in
                if case .summary(let spending) = step { spending } else { nil }
            }.first)
        #expect(week.summary.totalExpenses == eur("18.00"))
        #expect(week.summary.voucherExpenses == eur("8.00"))
    }
}
