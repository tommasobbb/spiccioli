import Foundation
import Testing

@testable import SpiccioliCore

@Suite("Balance shares: the accounts on Tu's balance card")
struct BalanceSharesTests {
    let fineco = UUID()
    let intesa = UUID()
    let satispay = UUID()
    let card = UUID()
    let dollars = UUID()

    func euro(_ amount: Decimal) -> Money { try! Money(amount, currency: "EUR") }

    @Test func largestFirstWithTheirPartOfTheTotal() {
        let shares = BalanceShares.largest(
            [fineco: euro(300), intesa: euro(100), satispay: euro(600)], currency: "EUR", limit: 3)
        #expect(shares.map(\.accountID) == [satispay, fineco, intesa])
        let parts = ["0.6", "0.3", "0.1"].map { Decimal(string: $0)! }
        #expect(shares.map(\.fraction) == parts)
    }

    @Test func keepsOnlyTheLimit() {
        let shares = BalanceShares.largest(
            [fineco: euro(300), intesa: euro(100), satispay: euro(600)], currency: "EUR", limit: 2)
        #expect(shares.map(\.accountID) == [satispay, fineco])
        // The part is of everything held, not only of the accounts shown.
        #expect(shares[0].fraction == Decimal(string: "0.6")!)
    }

    @Test func aDebtHoldsNothingAndDoesNotShrinkTheOthers() {
        let shares = BalanceShares.largest(
            [fineco: euro(400), card: euro(-250)], currency: "EUR", limit: 3)
        #expect(shares.map(\.accountID) == [fineco, card])
        #expect(shares.map(\.fraction) == [1, 0])
    }

    @Test func otherCurrenciesAreLeftOut() {
        let shares = BalanceShares.largest(
            [fineco: euro(100), dollars: try! Money(900, currency: "USD")], currency: "EUR",
            limit: 3)
        #expect(shares.map(\.accountID) == [fineco])
        #expect(shares[0].fraction == 1)
    }

    @Test func nothingHeldMeansNoParts() {
        let shares = BalanceShares.largest(
            [fineco: euro(0), card: euro(-20)], currency: "EUR", limit: 3)
        #expect(shares.map(\.fraction) == [0, 0])
    }

    @Test func equalBalancesKeepAStableOrder() {
        let first = BalanceShares.largest(
            [fineco: euro(50), intesa: euro(50)], currency: "EUR", limit: 2)
        let again = BalanceShares.largest(
            [intesa: euro(50), fineco: euro(50)], currency: "EUR", limit: 2)
        #expect(first == again)
    }
}

@Suite("Chart grid: round lines behind a chart")
struct ChartGridTests {
    @Test(arguments: [
        (Decimal(2010), 3, [Decimal(1000), 2000]),
        (Decimal(1284.6), 3, [Decimal(500), 1000]),
        (Decimal(50), 3, [Decimal(20), 40]),
        (Decimal(100), 2, [Decimal(50), 100]),
        (Decimal(9), 3, [Decimal(5)]),
    ])
    func roundLinesUpToTheTop(top: Decimal, count: Int, expected: [Decimal]) {
        #expect(ChartGrid.lines(upTo: top, count: count) == expected)
    }

    @Test func nothingForAnEmptyChart() {
        #expect(ChartGrid.lines(upTo: 0, count: 3).isEmpty)
        #expect(ChartGrid.lines(upTo: 100, count: 0).isEmpty)
    }
}
