import Foundation
import Testing

@testable import SpiccioliCore

/// A movement on `account`, one split per piece (all of `kind`).
private func block(
    on date: CalendarDay = day(24), account: UUID = UUID(), amount: String = "-10.00",
    original: Money? = nil, counterparty: String? = "ESSELUNGA SPA", description: String = "POS",
    title: String? = nil, pieces: [(String, SplitKind?)]? = nil
) -> MovementBlock {
    let money = eur(amount)
    return MovementBlock(
        movement: Movement(
            id: UUID(), accountID: account, sourceRecordID: UUID(), date: date, bookingDate: date,
            amount: money, originalAmount: original, baseAmount: money,
            counterparty: counterparty, description: description, title: title, status: .booked,
            origin: .source, review: .seen, mergedInto: nil, transferWith: nil,
            createdAt: Date(timeIntervalSince1970: 0)),
        splits: (pieces ?? [(amount, .expense)]).map { piece, kind in
            Split(id: UUID(), amount: eur(piece), kind: kind, classifiedBy: .user)
        },
        splitsVersion: 1)
}

@Suite("The Movimenti list")
struct MovementListTests {
    @Test func daysComeNewestFirstAndKeepTheOrderWithinADay() {
        let old = block(on: day(20))
        let first = block(on: day(24))
        let second = block(on: day(24))
        let days = MovementList.days(of: [first, second, old], account: nil, search: "")
        #expect(days.map(\.date) == [day(24), day(20)])
        #expect(days[0].blocks.map(\.id) == [first.id, second.id])
    }

    @Test func anAccountKeepsOnlyItsMovements() {
        let fineco = UUID()
        let mine = block(account: fineco)
        let days = MovementList.days(of: [mine, block()], account: fineco, search: "")
        #expect(days.flatMap(\.blocks).map(\.id) == [mine.id])
    }

    @Test(arguments: ["esselunga", "Pret", "caffè", "CAFFE", "milano"])
    func searchLooksAtTitleCounterpartyAndDescription(_ query: String) {
        let found = block(
            counterparty: "ESSELUNGA SPA", description: "POS MILANO", title: "Pret caffè")
        let days = MovementList.days(of: [found], account: nil, search: query)
        #expect(days.flatMap(\.blocks).map(\.id) == [found.id])
    }

    @Test func searchLeavesOutWhatDoesNotMatch() {
        #expect(MovementList.days(of: [block()], account: nil, search: "enel").isEmpty)
    }

    @Test(arguments: ["68,40", "68.40", "-68,40", "68,40 €", "68"])
    func aNumberFindsTheAmount(_ query: String) {
        let found = block(amount: "-68.40")
        let other = block(amount: "-6.84")
        let days = MovementList.days(of: [found, other], account: nil, search: query)
        #expect(days.flatMap(\.blocks).map(\.id) == [found.id])
    }

    @Test func aNumberFindsTheShopsAmountToo() {
        let found = block(amount: "-9.78", original: try! Money(8.45, currency: "GBP"))
        let days = MovementList.days(of: [found], account: nil, search: "8,45")
        #expect(days.count == 1)
    }

    @Test func theDayTotalLeavesTransfersOutAndCountsRefunds() {
        let salary = block(amount: "2150.00", pieces: [("2150.00", .income)])
        let transfer = block(amount: "-200.00", pieces: [("-200.00", .transfer)])
        let bill = block(amount: "-54.30")
        let refund = block(amount: "30.00", pieces: [("30.00", .refund)])
        let days = MovementList.days(
            of: [salary, transfer, bill, refund], account: nil, search: "")
        #expect(days[0].total == eur("2125.70"))
    }

    @Test func aWithdrawalCountsOnlyItsFee() {
        let withdrawal = block(
            amount: "-202.00", pieces: [("-200.00", .transfer), ("-2.00", .expense)])
        let days = MovementList.days(of: [withdrawal], account: nil, search: "")
        #expect(days[0].total == eur("-2.00"))
    }

    @Test func aMovementNotClassifiedCountsWhole() {
        let unclassified = block(amount: "-12.00", pieces: [("-12.00", nil)])
        let days = MovementList.days(of: [unclassified], account: nil, search: "")
        #expect(days[0].total == eur("-12.00"))
    }

    @Test func anAccountsRecentMovementsAreItsNewestAndCountAll() {
        let cash = UUID()
        let old = block(on: day(10), account: cash)
        let newer = block(on: day(20), account: cash)
        let newest = block(on: day(24), account: cash)
        let recent = MovementList.recent(
            of: [old, block(on: day(25)), newest, newer], account: cash, limit: 2)
        #expect(recent.blocks.map(\.id) == [newest.id, newer.id])
        #expect(recent.count == 3)
    }

    @Test func anAccountWithoutMovementsHasNoRecentOnes() {
        let recent = MovementList.recent(of: [block()], account: UUID(), limit: 5)
        #expect(recent.blocks.isEmpty)
        #expect(recent.count == 0)
    }
}
