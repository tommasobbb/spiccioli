import Foundation
import SpiccioliCore
import Testing

@testable import SpiccioliStore

/// The bank's 202 € withdrawal, not classified yet.
func atm() -> MovementBlock { bankCoffee("-202.00") }

/// Case 2: 200 € to Cash, 2 € of fee.
func withdrawalSplits(of block: MovementBlock) -> [Split] {
    [
        Split(
            id: UUID(), amount: eur("-200.00"), kind: .transfer, classifiedBy: .user,
            transferAccountID: cashID),
        Split(id: UUID(), amount: eur("-2.00"), kind: .expense, classifiedBy: .user),
    ]
}

/// A store with Cash, the bank account and the withdrawal from the bank.
func storeWithWithdrawal() throws -> (LocalStore, MovementBlock) {
    let store = try storeWithAccounts()
    let withdrawal = atm()
    try store.apply(page(2, [withdrawal]))
    return (store, withdrawal)
}

func halves(_ store: LocalStore) throws -> [MovementBlock] {
    try store.movementBlocks().filter { $0.movement.origin == .generated }
}

@Suite("Transfers in the store")
struct TransferStoreTests {
    @Test func aWithdrawalShowsOnCashAtOnceEvenOffline() throws {
        let (store, withdrawal) = try storeWithWithdrawal()

        try store.replaceSplits(withdrawalSplits(of: withdrawal), movementID: withdrawal.id)

        let half = try #require(try halves(store).first)
        #expect(half.movement.accountID == cashID)
        #expect(half.movement.transferWith == withdrawal.id)
        #expect(try store.balances()[cashID] == eur("200.00"))
        #expect(try store.pendingEditCount() == 2)  // the splits, then the half
    }

    @Test func splittingOffTheFeeShrinksTheSameHalf() throws {
        // All 202 € went to Cash; then the split editor says 2 € of it were a fee.
        let (store, withdrawal) = try storeWithWithdrawal()
        var all = withdrawal.splits[0]
        all.kind = .transfer
        all.transferAccountID = cashID
        try store.replaceSplits([all], movementID: withdrawal.id)
        let before = try #require(try halves(store).first)
        var moved = all
        moved.amount = eur("-200.00")
        let fee = Split(id: UUID.v7(), amount: eur("-2.00"), kind: .expense, classifiedBy: .auto)
        let block = try #require(try store.movementBlocks().first { $0.id == withdrawal.id })

        let splits = try block.edited([moved, fee], categories: CategoryTree([]))
        try store.replaceSplits(splits, movementID: withdrawal.id)

        let after = try #require(try halves(store).first)
        #expect(try halves(store).count == 1)
        #expect(after.id == before.id)
        #expect(after.movement.amount == eur("200.00"))
        #expect(try store.balances()[cashID] == eur("200.00"))
    }

    @Test func changingMyMindRemovesAHalfTheServerNeverSaw() throws {
        let (store, withdrawal) = try storeWithWithdrawal()
        try store.replaceSplits(withdrawalSplits(of: withdrawal), movementID: withdrawal.id)

        try store.replaceSplits([split("-202.00")], movementID: withdrawal.id)

        #expect(try halves(store).isEmpty)
        #expect(try store.pendingEditCount() == 1)  // only the new splits
        #expect(try store.balances()[cashID] == eur("0"))
    }

    @Test func aGeneratedHalfIsChangedThroughItsTransferOnly() throws {
        let (store, withdrawal) = try storeWithWithdrawal()
        try store.replaceSplits(withdrawalSplits(of: withdrawal), movementID: withdrawal.id)
        let half = try #require(try halves(store).first)

        #expect(throws: StoreError.invalidManualMovement(.notEditable)) {
            try store.replaceSplits([split("200.00", kind: .income)], movementID: half.id)
        }
    }

    @Test func aTransferToAnUnknownAccountIsRefused() throws {
        let (store, withdrawal) = try storeWithWithdrawal()
        var splits = withdrawalSplits(of: withdrawal)
        splits[0].transferAccountID = UUID()

        #expect(throws: StoreError.accountNotFound) {
            try store.replaceSplits(splits, movementID: withdrawal.id)
        }
    }

    @Test func onlyATransferNamesAnAccount() throws {
        let (store, withdrawal) = try storeWithWithdrawal()
        var splits = withdrawalSplits(of: withdrawal)
        splits[0].kind = .expense

        #expect(throws: StoreError.invalidTransfer(.notATransfer)) {
            try store.replaceSplits(splits, movementID: withdrawal.id)
        }
    }
}

@Suite("Transfers and the sync")
struct TransferSyncTests {
    @Test func theHalfReachesTheServerAndTheMacGeneratesNothingMore() async throws {
        let server = FakeServer()
        await server.add(bank())
        let withdrawal = await server.arriveFromBank(atm())
        let phone = try LocalStore.inMemory()
        let mac = try LocalStore.inMemory()
        let phoneEngine = SyncEngine(store: phone, remote: server)
        let macEngine = SyncEngine(store: mac, remote: server)
        try await phoneEngine.sync()

        try phone.replaceSplits(withdrawalSplits(of: withdrawal), movementID: withdrawal.id)
        try await phoneEngine.sync()
        try await macEngine.sync()

        let half = try #require(try halves(mac).first)
        #expect(await server.block(withdrawal.id)?.movement.transferWith == half.id)
        #expect(try mac.pendingEditCount() == 0)
        #expect(try phone.pendingEditCount() == 0)
        #expect(try mac.balances()[cashID] == eur("200.00"))
    }

    @Test func aWithdrawalRuleFillsCashOnItsOwn() async throws {
        let server = FakeServer()
        await server.add(bank())
        let phone = try LocalStore.inMemory()
        let engine = SyncEngine(store: phone, remote: server)
        try await engine.sync()
        try phone.saveRule(
            Rule(
                id: UUID.v7(), position: 0, text: "bar mario", kind: .transfer,
                transferAccountID: cashID, sure: true))
        try await engine.sync()

        let withdrawal = await server.arriveFromBank(atm())  // counterparty "BAR MARIO SRL"
        try await engine.sync()  // pulls it, classifies it, generates the half, pushes both

        let half = try #require(try halves(phone).first)
        #expect(half.movement.amount == eur("202.00"))
        #expect(await server.block(half.id)?.movement.transferWith == withdrawal.id)
        #expect(try phone.pendingEditCount() == 0)
    }
}

@Suite("Transfers between currencies in the store")
struct ForeignTransferStoreTests {
    @Test func aWithdrawalAbroadShowsOnTheDollarCashAndReachesTheServer() async throws {
        let server = FakeServer()
        await server.add(bank())
        let phone = try LocalStore.inMemory()
        let engine = SyncEngine(store: phone, remote: server)
        try await engine.sync()
        let dollars = try phone.createAccount(name: "Dollari", type: .cash, currency: "USD")
        let withdrawal = await server.arriveFromBank(atm())
        try await engine.sync()
        let moved = Split(
            id: withdrawal.splits[0].id, amount: eur("-202.00"), kind: .transfer,
            classifiedBy: .user, transferAccountID: dollars.id,
            transferAmount: Decimal(string: "216.2"))

        try phone.replaceSplits([moved], movementID: withdrawal.id)

        let half = try #require(try halves(phone).first)  // at once, even offline
        let arrived = try Money(parsing: "216.20", currency: "USD")
        #expect(half.movement.amount == arrived)
        #expect(half.movement.baseAmount == eur("202.00"))
        #expect(try phone.balances()[dollars.id] == arrived)

        try await engine.sync()

        #expect(await server.block(half.id)?.movement.transferWith == withdrawal.id)
        let source = try #require(try stored(phone, withdrawal.id))
        #expect(source.splits.map(\.transferAmount) == [Decimal(string: "216.2")])
        #expect(try phone.pendingEditCount() == 0)
    }
}
