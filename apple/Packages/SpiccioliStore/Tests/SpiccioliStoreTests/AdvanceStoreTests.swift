import Foundation
import SpiccioliCore
import Testing

@testable import SpiccioliStore

/// A dinner of 100 € paid for four, and 75 € that came back for it.
private func dinnerAndRefund(advance: Advance?) -> (MovementBlock, MovementBlock) {
    let expense = Split(
        id: UUID(), amount: eur("-1.20"), kind: .expense, classifiedBy: .user, advance: advance)
    let dinner = coffee(splits: [expense])
    let back = Split(
        id: UUID(), amount: eur("1.20"), kind: .refund, classifiedBy: .user,
        allocations: [RefundAllocation(expenseSplitID: expense.id, amount: eur("0.90"))])
    var refund = coffee(splits: [back])
    refund.movement = Movement(
        id: refund.movement.id, accountID: cashID, sourceRecordID: nil,
        date: refund.movement.date, bookingDate: nil, amount: eur("1.20"),
        originalAmount: nil, baseAmount: eur("1.20"), counterparty: "Marco", description: "",
        title: nil, status: .booked, origin: .source, review: .new, mergedInto: nil,
        transferWith: nil, createdAt: refund.movement.createdAt)
    return (dinner, refund)
}

@Suite("Advances and refunds in the store")
struct AdvanceStoreTests {
    @Test(arguments: [
        Advance(mode: .equalSplit(parts: 4)),
        Advance(mode: .myPart(eur("0.30")), closedOn: try! CalendarDay(iso: "2026-11-30")),
        Advance(mode: .unknown),
    ])
    func anAdvanceAndAllocationsComeBackAsTheServerSentThem(advance: Advance) throws {
        let store = try LocalStore.inMemory()
        let (dinner, refund) = dinnerAndRefund(advance: advance)

        try store.apply(page(1, [dinner, refund]))

        #expect(try stored(store, dinner.id) == dinner)
        #expect(try stored(store, refund.id) == refund)
        #expect(Set(try store.movementBlocks()) == [dinner, refund])
    }

    @Test func anEditWaitingOfflineKeepsTheAdvanceAndTheAllocations() throws {
        let store = try LocalStore.inMemory()
        let (dinner, refund) = dinnerAndRefund(advance: nil)
        var plain = refund
        plain.splits[0].allocations = []
        try store.apply(page(1, [dinner, plain]))
        var divided = dinner.splits
        divided[0].advance = Advance(mode: .equalSplit(parts: 4))

        try store.replaceSplits(divided, movementID: dinner.id)
        try store.replaceSplits(refund.splits, movementID: refund.id)

        let visible = Dictionary(
            uniqueKeysWithValues: try store.movementBlocks().map { ($0.id, $0) })
        #expect(visible[dinner.id]?.splits == divided)
        #expect(visible[refund.id]?.splits == refund.splits)
        let queued = try store.pendingMutations().compactMap { mutation -> [Split]? in
            if case .replaceSplits(_, _, _, let splits) = mutation { splits } else { nil }
        }
        #expect(queued == [divided, refund.splits])
    }

    @Test func aRefundMatchedForMoreThanItIsIsRefused() throws {
        let store = try LocalStore.inMemory()
        let (dinner, refund) = dinnerAndRefund(advance: nil)
        try store.apply(page(1, [dinner, refund]))
        var tooMuch = refund.splits
        tooMuch[0].allocations[0].amount = eur("1.21")

        #expect(throws: StoreError.invalidAdvance(.allocationsExceedRefund)) {
            try store.replaceSplits(tooMuch, movementID: refund.id)
        }
        #expect(try store.pendingEditCount() == 0)
    }

    @Test func aDeletedMovementTakesItsAllocationsWithIt() throws {
        let store = try LocalStore.inMemory()
        let (dinner, refund) = dinnerAndRefund(advance: Advance(mode: .equalSplit(parts: 4)))
        try store.apply(page(1, [dinner, refund]))

        try store.apply(page(2, [refund], deleted: true))

        let left = try store.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM refund_allocations")
        }
        #expect(left == 0)
        #expect(try store.movementBlocks() == [dinner])
    }
}
