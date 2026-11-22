import Foundation
import Testing

@testable import SpiccioliCore

/// The 202 € withdrawal of case 2, already split: 200 € moved to `account`, 2 € of fee.
func withdrawal(to account: Account = cashAccount) -> MovementBlock {
    var atm = fromBank("-202.00")
    atm.splits = [
        Split(
            id: UUID(), amount: eur("-200.00"), kind: .transfer, classifiedBy: .user,
            transferAccountID: account.id),
        Split(id: UUID(), amount: eur("-2.00"), kind: .expense, classifiedBy: .user),
    ]
    return atm
}

let accounts = [cashAccount, bankAccount]

/// The generated halves the mutations create or change.
func upserts(_ mutations: [Mutation]) -> [MovementBlock] {
    mutations.compactMap {
        if case .upsertGeneratedMovement(_, let block, _) = $0 { block } else { nil }
    }
}

@Suite("Transfers to a manual account")
struct TransfersTests {
    @Test func aWithdrawalPutsTheMoneyOnCash() throws {
        // Case 2: one movement, two splits; the other half on Cash is generated.
        let atm = withdrawal()

        let halves = upserts(Transfers.mutations(for: [atm], accounts: accounts, newID: UUID.init))

        #expect(halves.count == 1)
        let half = try #require(halves.first)

        #expect(half.movement.accountID == cashAccount.id)
        #expect(half.movement.amount == eur("200.00"))
        #expect(half.movement.origin == .generated)
        #expect(half.movement.transferWith == atm.id)
        #expect((half.movement.status, half.movement.review) == (.booked, .seen))
        #expect(half.movement.bookingDate == atm.movement.date)
        #expect(half.splits.map(\.kind) == [.transfer])
        #expect(half.splits.map(\.transferAccountID) == [bankAccount.id])
        try half.movement.checkSplits(half.splits)
        let cash = Balances.balance(
            of: cashAccount, snapshots: [], movements: [atm.movement, half.movement])
        #expect(cash == eur("200.00"))
    }

    @Test func everyDeviceGeneratesTheSameHalf() {
        let atm = withdrawal()

        let first = Transfers.halves(for: [atm], accounts: accounts)
        let second = Transfers.halves(for: [atm], accounts: accounts)

        #expect(first == second)
        #expect(first.keys.first.map { $0 != atm.splits[0].id } == true)
    }

    @Test func nothingChangesOnceTheHalfIsThere() {
        let atm = withdrawal()
        let half = Transfers.halves(for: [atm], accounts: accounts).values.first!

        #expect(
            Transfers.mutations(for: [atm, half], accounts: accounts, newID: UUID.init).isEmpty)
    }

    @Test func theHalfFollowsANewAmountKeepingMyTitle() {
        let atm = withdrawal()
        var half = Transfers.halves(for: [atm], accounts: accounts).values.first!
        half.movement.title = "Bancomat"
        half.splitsVersion = 7
        var smaller = atm  // same ids: now 150 € to cash and 52 € of something else
        smaller.splits[0].amount = eur("-150.00")
        smaller.splits[1].amount = eur("-52.00")

        let mutations = Transfers.mutations(
            for: [smaller, half], accounts: accounts, newID: UUID.init)

        guard case .upsertGeneratedMovement(_, let updated, let base) = mutations.first else {
            Issue.record("expected the half to be rewritten")
            return
        }
        #expect(mutations.count == 1)
        #expect((updated.id, base) == (half.id, 7))
        #expect(updated.movement.amount == eur("150.00"))
        #expect(updated.movement.title == "Bancomat")
    }

    @Test func aHalfWithoutItsTransferIsDeleted() {
        let atm = withdrawal()
        let half = Transfers.halves(for: [atm], accounts: accounts).values.first!
        var expense = atm
        expense.splits = [split("-202.00")]

        let mutations = Transfers.mutations(
            for: [expense, half], accounts: accounts, newID: UUID.init)

        guard case .deleteMovement(_, let movementID) = mutations.first else {
            Issue.record("expected the half to be deleted")
            return
        }
        #expect(mutations.count == 1)
        #expect(movementID == half.id)
    }

    @Test func aHalfWhoseMovementIsGoneIsDeleted() {
        let half = Transfers.halves(for: [withdrawal()], accounts: accounts).values.first!

        let mutations = Transfers.mutations(for: [half], accounts: accounts, newID: UUID.init)

        #expect(mutations.count == 1)
    }

    @Test func onlyAManualAccountGetsAGeneratedHalf() {
        let savings = Account(
            id: UUID(), connectionID: UUID(), name: "Risparmi", type: .savings, feed: .bank,
            currency: "EUR")

        let halves = Transfers.halves(
            for: [withdrawal(to: savings)], accounts: accounts + [savings])

        #expect(halves.isEmpty)
    }

    @Test func aTransferWithoutItsAccountWaits() {
        var atm = withdrawal()
        atm.splits[0].transferAccountID = nil

        #expect(Transfers.halves(for: [atm], accounts: accounts).isEmpty)
    }

    @Test func aGeneratedHalfNeverGeneratesAnother() {
        // The half on Cash is a transfer back to the bank account: no half of the half.
        let half = Transfers.halves(for: [withdrawal()], accounts: accounts).values.first!

        #expect(Transfers.halves(for: [half], accounts: accounts).isEmpty)
    }
}

@Suite("Which accounts a block transfers to")
struct TransferAccountTests {
    @Test func aWithdrawalWithAFeeIsFine() throws {
        let atm = withdrawal()

        try atm.movement.checkTransferAccounts(atm.splits)
    }

    @Test func onlyATransferNamesAnAccount() {
        var atm = withdrawal()
        atm.splits[0].kind = .expense

        #expect(throws: TransferError.notATransfer) {
            try atm.movement.checkTransferAccounts(atm.splits)
        }
    }

    @Test func neverToTheSameAccount() {
        var atm = withdrawal()
        atm.splits[0].transferAccountID = atm.movement.accountID

        #expect(throws: TransferError.sameAccount) {
            try atm.movement.checkTransferAccounts(atm.splits)
        }
    }

    @Test func oneOtherHalfPerMovement() {
        var atm = withdrawal()
        atm.splits[1].kind = .transfer
        atm.splits[1].transferAccountID = UUID()

        #expect(throws: TransferError.moreThanOne) {
            try atm.movement.checkTransferAccounts(atm.splits)
        }
    }

    @Test func classifyingAsATransferNamesTheAccount() throws {
        let splits = try fromBank("-50.00").classified(
            as: .transfer, category: nil, transferAccountID: cashAccount.id)
        let expense = try fromBank("-50.00").classified(
            as: .expense, category: nil, transferAccountID: cashAccount.id)

        #expect(splits.map(\.transferAccountID) == [cashAccount.id])
        #expect(expense.map(\.transferAccountID) == [nil])
    }
}

@Suite("Derived ids")
struct DerivedIDTests {
    @Test func theSameInputGivesTheSameID() {
        let id = UUID()

        #expect(UUID.derived(from: id, purpose: "a") == UUID.derived(from: id, purpose: "a"))
        #expect(UUID.derived(from: id, purpose: "a") != UUID.derived(from: id, purpose: "b"))
    }

    @Test func aDerivedIDIsAVersion8UUID() {
        let bytes = UUID.derived(from: UUID(), purpose: "a").uuid

        #expect(bytes.6 >> 4 == 8)
        #expect(bytes.8 >> 6 == 0b10)
    }
}
