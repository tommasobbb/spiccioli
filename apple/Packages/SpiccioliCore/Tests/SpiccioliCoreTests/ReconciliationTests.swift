import Foundation
import Testing

@testable import SpiccioliCore

/// The bank's row for a payment: from a source, not classified yet.
func fromBank(
    _ amount: String = "-5.00", on account: Account = bankAccount, day: CalendarDay = day(21),
    id: UUID = UUID.v7()
) -> MovementBlock {
    MovementBlock(
        movement: Movement(
            id: id, accountID: account.id, sourceRecordID: UUID(), date: day, bookingDate: day,
            amount: eur(amount), originalAmount: nil, baseAmount: eur(amount),
            counterparty: "BAR MARIO SRL", description: "POS 1234", title: nil, status: .booked,
            origin: .source, review: .new, mergedInto: nil, transferWith: nil,
            createdAt: Date()),
        splits: [Split(id: UUID(), amount: eur(amount), kind: nil, classifiedBy: .auto)],
        splitsVersion: 4)
}

func merges(_ mutations: [Mutation]) -> [(survivor: UUID, merged: UUID)] {
    mutations.compactMap {
        if case .mergeMovements(_, let survivor, let merged) = $0 {
            (survivor, merged)
        } else {
            nil
        }
    }
}

@Suite("Level 2: the same payment in two movements")
struct ReconciliationTests {
    let ids: () -> UUID = { UUID.v7() }

    @Test func case4ACoffeeTypedOnTheGoMeetsTheBanksRow() throws {
        // I type the coffee first (smaller v7 id), the bank's row arrives the next day.
        let mine = typed("-5.00", on: bankAccount, day: day(20))
        let bank = fromBank("-5.00", day: day(21), id: UUID.v7(now: Date() + 60))

        let mutations = Reconciliation.mutations(for: [mine, bank], newID: ids)

        #expect(mutations.count == 1)
        let merge = try #require(merges(mutations).first)
        #expect((merge.survivor, merge.merged) == (mine.id, bank.id))
        // Shown before the server confirms: the bank's facts, my meaning.
        let shown = Reconciliation.merged(survivor: mine, other: bank)
        #expect(shown.movement.counterparty == "BAR MARIO SRL")
        #expect(shown.movement.date == day(21))
        #expect(shown.movement.origin == .manual)
        #expect(shown.splits == mine.splits)
    }

    @Test func whenTheBankCameFirstMyMeaningMovesToItsMovement() throws {
        let bank = fromBank("-5.00", day: day(20), id: UUID.v7(now: Date() - 60))
        let mine = typed("-5.00", on: bankAccount, day: day(20))  // typed later: bigger id

        let mutations = Reconciliation.mutations(for: [bank, mine], newID: ids)

        #expect(merges(mutations).map(\.survivor) == [bank.id])
        guard case .replaceSplits(_, let movementID, let base, let splits) = mutations.last else {
            Issue.record("expected my splits on the bank's movement")
            return
        }
        #expect(movementID == bank.id)
        #expect(base == 4)
        #expect(splits.map(\.kind) == [.expense])
        #expect(splits.map(\.classifiedBy) == [.user])
        #expect(splits[0].id != mine.splits[0].id)  // those belong to the movement going away
    }

    @Test func twoCandidatesAreNotMergedOnTheirOwn() {
        let mine = typed("-5.00", on: bankAccount, day: day(20))

        let mutations = Reconciliation.mutations(
            for: [mine, fromBank(day: day(20)), fromBank(day: day(21))], newID: ids)

        #expect(mutations.isEmpty)
    }

    @Test func twoTypedCoffeesForOneRowAreNotMergedOnTheirOwn() {
        let mutations = Reconciliation.mutations(
            for: [
                typed("-5.00", on: bankAccount, day: day(20)),
                typed("-5.00", on: bankAccount, day: day(21)), fromBank(day: day(21)),
            ], newID: ids)

        #expect(mutations.isEmpty)
    }

    @Test(arguments: [
        ("-5.10", 21, true), ("-5.00", 25, true), ("-5.00", 23, false), ("5.00", 21, true),
    ])
    func amountAndDatesMustBeClose(_ amount: String, _ bankDay: Int, _ apart: Bool) {
        let mine = typed("-5.00", on: bankAccount, day: day(20))
        let bank = fromBank(amount, day: day(bankDay))

        #expect(Reconciliation.mutations(for: [mine, bank], newID: ids).isEmpty == apart)
    }

    @Test func otherAccountsDoNotMatch() {
        let mine = typed("-5.00", on: cashAccount, day: day(20))

        #expect(Reconciliation.mutations(for: [mine, fromBank(day: day(20))], newID: ids).isEmpty)
    }

    @Test func twoBankRowsAreNeverMergedHere() {
        let mutations = Reconciliation.mutations(
            for: [fromBank(day: day(20)), fromBank(day: day(20))], newID: ids)

        #expect(mutations.isEmpty)
    }

    @Test func whenBothCarryMyMeaningTheAppDoesNotChoose() {
        let mine = typed("-5.00", on: bankAccount, day: day(20))
        var bank = fromBank(day: day(20))
        bank.splits[0].classifiedBy = .user

        #expect(Reconciliation.mutations(for: [mine, bank], newID: ids).isEmpty)
    }

    @Test func anAlreadyMergedMovementIsLeftAlone() {
        let mine = typed("-5.00", on: bankAccount, day: day(20))
        var bank = fromBank(day: day(20))
        bank.movement.mergedInto = mine.id

        #expect(Reconciliation.mutations(for: [mine, bank], newID: ids).isEmpty)
    }
}
