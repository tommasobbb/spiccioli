import Foundation
import Testing

@testable import SpiccioliCore

private func expense(_ amount: String, _ mode: Advance.Mode? = nil) -> Split {
    Split(
        id: UUID(), amount: eur(amount), kind: .expense, classifiedBy: .user,
        advance: mode.map { Advance(mode: $0) })
}

@Suite("Matching a refund by hand")
struct RefundMatchingTests {
    let restaurants = category(nil, key: "restaurants")

    @Test func openAdvancesComeFirstThenRecentExpenses() {
        let oldDinner = spending([expense("-100", .equalSplit(parts: 4))], on: day(3, month: 6))
        let groceries = spending([expense("-40")], on: day(2))
        let septemberBook = spending([expense("-15")], on: day(20, month: 9))
        let tooOld = spending([expense("-15")], on: day(31, month: 8))
        let afterwards = spending([expense("-8")], on: day(20))
        let refund = spending(
            [Split(id: UUID(), amount: eur("75"), kind: nil, classifiedBy: .auto)], on: day(5))
        let blocks = [oldDinner, groceries, septemberBook, tooOld, afterwards, refund]

        let candidates = Advances(blocks).refundCandidates(
            for: refund, splitID: refund.splits[0].id, in: blocks)

        #expect(candidates.map(\.movement.id) == [oldDinner.id, groceries.id, septemberBook.id])
        #expect(candidates.map(\.isOpen) == [true, false, false])
    }

    @Test func whatTheRefundAlreadyPaysBackStaysACandidate() {
        let paidBack = expense("-100", .equalSplit(parts: 4))
        let dinner = spending([paidBack], on: day(3, month: 6))
        let back = Split(
            id: UUID(), amount: eur("75"), kind: .refund, classifiedBy: .user,
            allocations: [RefundAllocation(expenseSplitID: paidBack.id, amount: eur("75"))])
        let refund = spending([back], on: day(5))

        let candidates = Advances([dinner, refund]).refundCandidates(
            for: refund, splitID: back.id, in: [dinner, refund])

        #expect(candidates.map(\.id) == [paidBack.id])
        #expect(candidates.first?.status?.state == .settled)
    }

    @Test func matchingMakesTheSplitARefundOfMine() throws {
        let dinner = expense("-100", .equalSplit(parts: 4))
        let incoming = spending([
            Split(id: UUID(), amount: eur("75"), kind: .income, classifiedBy: .auto)
        ])
        let allocation = RefundAllocation(expenseSplitID: dinner.id, amount: eur("75"))

        let splits = try incoming.matchingRefund(
            incoming.splits[0].id, to: [allocation], categoryID: restaurants.id)

        #expect(splits.map(\.kind) == [.refund])
        #expect(splits.map(\.classifiedBy) == [.user])
        #expect(splits.map(\.categoryID) == [restaurants.id])
        #expect(splits.first?.allocations == [allocation])
    }

    @Test func matchingMoreThanCameInIsRefused() {
        let incoming = spending([
            Split(id: UUID(), amount: eur("75"), kind: nil, classifiedBy: .auto)
        ])

        #expect(throws: AdvanceError.allocationsExceedRefund) {
            try incoming.matchingRefund(
                incoming.splits[0].id,
                to: [RefundAllocation(expenseSplitID: UUID(), amount: eur("80"))], categoryID: nil)
        }
    }

    @Test func onlyMoneyThatCameInCanBeARefund() {
        let out = spending([expense("-10")])
        let split = spending([
            Split(id: UUID(), amount: eur("50"), kind: .income, classifiedBy: .user),
            Split(id: UUID(), amount: eur("25"), kind: .refund, classifiedBy: .user),
        ])

        #expect(out.refundSplit == nil)
        #expect(split.refundSplit?.amount == eur("25"))
    }
}
