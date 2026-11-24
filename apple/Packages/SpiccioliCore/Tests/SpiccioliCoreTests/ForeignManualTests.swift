import Foundation
import Testing

@testable import SpiccioliCore

let dollarCash = Account(
    id: UUID(), connectionID: nil, name: "Dollari", type: .cash, feed: .manual, currency: "USD")
let dollarPocket = Account(
    id: UUID(), connectionID: UUID(), name: "Revolut USD", type: .current, feed: .bank,
    currency: "USD")

func usd(_ amount: String) -> Money {
    try! Money(parsing: amount, currency: "USD")
}

func typedInDollars(_ amount: String = "-11.00") -> MovementBlock {
    try! MovementBlock.typed(
        account: dollarCash, date: day(20), amount: usd(amount), baseCurrency: "EUR",
        counterparty: "Taxi", kind: .expense, category: nil)
}

/// What the server sends back: the same movement with its value in euros.
func valued(_ block: MovementBlock, at base: String) -> MovementBlock {
    let m = block.movement
    var valued = block
    valued.movement = Movement(
        id: m.id, accountID: m.accountID, sourceRecordID: nil, date: m.date,
        bookingDate: m.bookingDate, amount: m.amount, originalAmount: nil, baseAmount: eur(base),
        counterparty: m.counterparty, description: m.description, title: m.title,
        status: m.status, origin: m.origin, review: m.review, mergedInto: nil,
        transferWith: m.transferWith, createdAt: m.createdAt)
    return valued
}

@Suite("Manual accounts in a foreign currency")
struct ForeignManualTests {
    @Test func aTypedForeignAmountWaitsForItsRate() {
        let block = typedInDollars()

        #expect(block.movement.amount == usd("-11.00"))
        #expect(block.movement.baseAmount == eur("0"))
        #expect(block.movement.isAwaitingRate)
    }

    @Test func anAmountInTheBaseCurrencyIsItsOwnValue() {
        let block = typed("-5.00")

        #expect(block.movement.baseAmount == eur("-5.00"))
        #expect(!block.movement.isAwaitingRate)
    }

    @Test func theServersValueStaysWhenOnlyTheDescriptionChanges() throws {
        let block = valued(typedInDollars(), at: "-10.00")

        let edited = try block.editedByHand(
            account: dollarCash, date: day(20), amount: usd("-11.00"), counterparty: "Uber",
            description: "")

        #expect(edited.movement.baseAmount == eur("-10.00"))
        #expect(!edited.movement.isAwaitingRate)
    }

    @Test func aNewAmountOrDayWaitsForTheServerAgain() throws {
        let block = valued(typedInDollars(), at: "-10.00")

        let newAmount = try block.editedByHand(
            account: dollarCash, date: day(20), amount: usd("-12.00"), counterparty: "Taxi",
            description: "")
        let newDay = try block.editedByHand(
            account: dollarCash, date: day(21), amount: usd("-11.00"), counterparty: "Taxi",
            description: "")

        #expect(newAmount.movement.isAwaitingRate)
        #expect(newDay.movement.isAwaitingRate)
    }

    @Test func aMovementWaitingForItsRateCountsNothingYet() {
        let food = category(nil, key: "food", position: 0)
        var waiting = typedInDollars("-1000.00")
        waiting.splits[0].categoryID = food.id

        let result = Summary.spending(
            of: [waiting, spending([split("-30.00", .expense, in: food)])],
            in: CalendarMonth(containing: day(1)), categories: CategoryTree([food]),
            baseCurrency: "EUR")

        #expect(result.totalExpenses == eur("30.00"))
    }

    @Test func aCountedForeignCashGapWaitsForItsRate() throws {
        let count = try CashCount(
            account: dollarCash, counted: usd("30"), expected: usd("40"), baseCurrency: "EUR",
            today: day(21))

        #expect(count.difference?.movement.amount == usd("-10"))
        #expect(count.difference?.movement.isAwaitingRate == true)
    }

    @Test func theHalfInTheSameForeignCurrencyMirrorsTheSourcesValue() throws {
        // 110 $ from the dollar pocket, worth 100 €: 99 $ to the dollar cash, 11 $ of fee.
        let atm = MovementBlock(
            movement: Movement(
                id: UUID(), accountID: dollarPocket.id, sourceRecordID: UUID(), date: day(20),
                bookingDate: day(20), amount: usd("-110.00"), originalAmount: nil,
                baseAmount: eur("-100.00"), counterparty: "ATM", description: "", title: nil,
                status: .booked, origin: .source, review: .seen, mergedInto: nil,
                transferWith: nil, createdAt: Date(timeIntervalSince1970: 0)),
            splits: [
                Split(
                    id: UUID(), amount: usd("-99.00"), kind: .transfer, classifiedBy: .user,
                    transferAccountID: dollarCash.id),
                Split(id: UUID(), amount: usd("-11.00"), kind: .expense, classifiedBy: .user),
            ], splitsVersion: 1)

        let half = try #require(
            Transfers.halves(for: [atm], accounts: [dollarCash, dollarPocket]).values.first)

        #expect(half.movement.amount == usd("99.00"))
        #expect(half.movement.baseAmount == eur("90.00"))
    }

    @Test func aNewAccountCanBeInTheBaseCurrencyOrOneTheECBPublishes() {
        let choices = Currencies.choices(base: "EUR")

        #expect(choices.first == "EUR")
        #expect(choices.filter { $0 == "EUR" }.count == 1)
        #expect(choices.contains("USD"))
        #expect(Array(choices.dropFirst()) == choices.dropFirst().sorted())
    }
}
