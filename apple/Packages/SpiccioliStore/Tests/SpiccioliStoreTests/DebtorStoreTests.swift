import Foundation
import SpiccioliCore
import Testing

@testable import SpiccioliStore

private let marco = Person(id: UUID(), name: "Marco")
private let luca = Person(id: UUID(), name: "Luca")

/// A dinner Marco and Luca owe me part of, and money that came in from Marco Rossi.
private func dinnerOwedAndMoneyIn() -> (MovementBlock, MovementBlock) {
    let expense = Split(
        id: UUID(), amount: eur("-1.20"), kind: .expense, classifiedBy: .user,
        advance: Advance(
            mode: .equalSplit(parts: 4),
            debtors: [Debtor(personID: marco.id, share: eur("0.40")), Debtor(personID: luca.id)]))
    let dinner = coffee(splits: [expense])
    var money = coffee(splits: [
        Split(id: UUID(), amount: eur("0.30"), kind: nil, classifiedBy: .auto)
    ])
    money.movement = Movement(
        id: money.movement.id, accountID: cashID, sourceRecordID: nil,
        date: money.movement.date, bookingDate: nil, amount: eur("0.30"), originalAmount: nil,
        baseAmount: eur("0.30"), counterparty: "MARCO ROSSI", description: "", title: nil,
        status: .booked, origin: .source, review: .new, mergedInto: nil, transferWith: nil,
        createdAt: money.movement.createdAt)
    return (dinner, money)
}

private func withPeople(_ page: ChangePage, _ people: [Person]) -> ChangePage {
    ChangePage(
        until: page.until, hasMore: page.hasMore, accounts: page.accounts,
        people: people.map { Synced($0, version: page.until, deletedAt: nil) },
        movements: page.movements)
}

@Suite("People and debtors in the store")
struct DebtorStoreTests {
    @Test func peopleAndDebtorsComeBackAsTheServerSentThem() throws {
        let store = try LocalStore.inMemory()
        let (dinner, money) = dinnerOwedAndMoneyIn()

        try store.apply(withPeople(page(1, [dinner, money]), [marco, luca]))

        #expect(try stored(store, dinner.id) == dinner)
        #expect(Set(try store.people()) == [marco, luca])
    }

    @Test func aPersonAddedOfflineShowsAtOnceAndWaitsToGoUp() throws {
        let store = try LocalStore.inMemory()

        let anna = try store.addPerson(named: "  Anna ")

        #expect(anna.name == "Anna")
        #expect(try store.people() == [anna])
        #expect(try store.pendingMutations().map(\.target) == [.person(anna.id)])
    }

    @Test func aPersonNeedsAName() throws {
        let store = try LocalStore.inMemory()

        #expect(throws: StoreError.nameRequired) { try store.addPerson(named: "  ") }
    }

    @Test func debtorsAndASenderWaitingOfflineSurviveTheOutbox() throws {
        let store = try LocalStore.inMemory()
        let (dinner, money) = dinnerOwedAndMoneyIn()
        try store.apply(withPeople(page(1, [dinner, money]), [marco, luca]))
        var refund = money.splits
        refund[0].kind = .refund
        refund[0].personID = marco.id
        refund[0].allocations = [
            RefundAllocation(expenseSplitID: dinner.splits[0].id, amount: eur("0.30"))
        ]

        try store.replaceSplits(dinner.splits, movementID: dinner.id)
        try store.replaceSplits(refund, movementID: money.id)

        let queued = try store.pendingMutations().compactMap { mutation -> [Split]? in
            if case .replaceSplits(_, _, _, let splits) = mutation { splits } else { nil }
        }
        #expect(queued == [dinner.splits, refund])
    }

    @Test func yesToASuggestedRefundSaysWhoSentIt() throws {
        let store = try LocalStore.inMemory()
        let (dinner, money) = dinnerOwedAndMoneyIn()
        try store.apply(withPeople(page(1, [dinner, money]), [marco, luca]))
        let suggestion = Suggestion(.refund, money.id, dinner.splits[0].id)

        try store.accept(suggestion)

        let refund = try #require(try store.movementBlocks().first { $0.id == money.id })
        #expect(refund.splits.map(\.personID) == [marco.id])
    }
}
