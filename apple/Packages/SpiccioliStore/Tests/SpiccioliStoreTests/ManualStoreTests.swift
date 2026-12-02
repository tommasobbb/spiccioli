import Foundation
import SpiccioliCore
import Testing

@testable import SpiccioliStore

// MARK: - Fixtures

let bankID = UUID()

func bank() -> Account {
    Account(
        id: bankID, connectionID: UUID(), name: "Conto", type: .current, feed: .bank,
        currency: "EUR")
}

func cashAccount() -> Account { cash().value }

func typedCoffee(
    _ amount: String = "-1.20", on account: Account = cashAccount(),
    day: Int = 20, now: Date = Date()
) -> MovementBlock {
    try! MovementBlock.typed(
        account: account, date: try! CalendarDay(year: 2026, month: 11, day: day),
        amount: eur(amount), baseCurrency: "EUR",
        counterparty: "Bar", kind: .expense, category: nil, now: now)
}

/// The bank's row for the coffee, arriving a day later.
func bankCoffee(_ amount: String = "-1.20", day: Int = 21, now: Date = Date()) -> MovementBlock {
    MovementBlock(
        movement: Movement(
            id: UUID.v7(now: now), accountID: bankID, sourceRecordID: UUID(),
            date: try! CalendarDay(year: 2026, month: 11, day: day),
            bookingDate: try! CalendarDay(year: 2026, month: 11, day: day), amount: eur(amount),
            originalAmount: nil, baseAmount: eur(amount), counterparty: "BAR MARIO SRL",
            description: "POS", title: nil, status: .booked, origin: .source, review: .new,
            mergedInto: nil, transferWith: nil, createdAt: now),
        splits: [Split(id: UUID(), amount: eur(amount), kind: nil, classifiedBy: .auto)],
        splitsVersion: 1)
}

func storeWithAccounts() throws -> LocalStore {
    let store = try LocalStore.inMemory()
    try store.apply(
        ChangePage(
            until: 1, hasMore: false,
            accounts: [cash(), Synced(bank(), version: 1, deletedAt: nil)]))
    return store
}

// MARK: - Tests

@Suite("Movements I type")
struct TypedMovementStoreTests {
    @Test func aTypedMovementShowsAtOnceAndWaits() throws {
        let store = try storeWithAccounts()
        let coffee = typedCoffee()

        try store.saveTypedMovement(coffee)

        #expect(try store.movementBlocks().map(\.id) == [coffee.id])
        #expect(try store.pendingEditCount() == 1)
    }

    @Test func editingItBeforeItIsSentReplacesThePendingOne() throws {
        let store = try storeWithAccounts()
        let coffee = typedCoffee()
        try store.saveTypedMovement(coffee)

        let edited = try coffee.editedByHand(
            account: cashAccount(), date: coffee.movement.date, amount: eur("-1.50"),
            counterparty: "Bar", description: "")
        try store.saveTypedMovement(edited)

        #expect(try store.pendingEditCount() == 1)
        #expect(try store.movementBlocks().first?.movement.amount == eur("-1.50"))
    }

    @Test func aForeignMovementWaitsForItsRateUntilTheServerAnswers() throws {
        let store = try storeWithAccounts()
        let dollars = try store.createAccount(name: "Dollari", type: .cash, currency: "USD")
        let taxi = try MovementBlock.typed(
            account: dollars, date: try CalendarDay(year: 2026, month: 11, day: 20),
            amount: try Money(parsing: "-11.00", currency: "USD"), baseCurrency: "EUR",
            counterparty: "Taxi", kind: .expense, category: nil)

        try store.saveTypedMovement(taxi)

        let shown = try #require(try store.movementBlocks().first { $0.id == taxi.id })
        #expect(shown.movement.baseAmount == eur("0"))
        #expect(shown.movement.isAwaitingRate)
        #expect(try store.accounts().first { $0.id == dollars.id }?.currency == "USD")
        #expect(try store.balances()[dollars.id] == (try Money(parsing: "-11", currency: "USD")))
    }

    @Test func classifyingATypedMovementTravelsWithItsFacts() throws {
        let store = try storeWithAccounts()
        let coffee = typedCoffee()
        try store.saveTypedMovement(coffee)
        var splits = coffee.splits
        splits[0].kind = .refund

        try store.replaceSplits(splits, movementID: coffee.id)

        #expect(try store.pendingEditCount() == 1)
        #expect(try store.movementBlocks().first?.splits.first?.kind == .refund)
    }

    @Test func deletingOneNeverSentStillTellsTheServerOnceReleased() throws {
        let store = try storeWithAccounts()
        let coffee = typedCoffee()
        try store.saveTypedMovement(coffee)

        let held = try store.deleteTypedMovement(id: coffee.id)

        #expect(try store.movementBlocks().isEmpty)
        #expect(try store.pendingMutations().count == 1)  // its creation, which may be going out
        store.release(held)
        #expect(try store.pendingMutations().count == 2)
    }

    @Test func aBankMovementIsNotDeletedByHand() throws {
        let store = try storeWithAccounts()
        let row = bankCoffee()
        try store.apply(page(2, [row]))

        #expect(throws: StoreError.invalidManualMovement(.notEditable)) {
            try store.deleteTypedMovement(id: row.id)
        }
    }

    @Test func anUnknownAccountIsRefused() throws {
        let store = try LocalStore.inMemory()

        #expect(throws: StoreError.accountNotFound) { try store.saveTypedMovement(typedCoffee()) }
    }
}

@Suite("Manual accounts and the cash count")
struct ManualAccountStoreTests {
    @Test func aNewManualAccountShowsAtOnce() throws {
        let store = try storeWithAccounts()

        let vouchers = try store.createAccount(
            name: " Buoni ", type: .mealVouchers, currency: "EUR")

        let shown = try #require(try store.accounts().first { $0.id == vouchers.id })
        #expect(shown.name == "Buoni")
        #expect(try store.balances()[vouchers.id] == eur("0"))
    }

    @Test func bankAccountsAndTypeChangesAreRefused() throws {
        let store = try storeWithAccounts()
        var renamed = cashAccount()
        renamed.name = "Portafoglio"
        try store.saveAccount(renamed)

        #expect(throws: StoreError.invalidAccount) { try store.saveAccount(bank()) }
        let changed = Account(
            id: cashID, connectionID: nil, name: "X", type: .other, feed: .manual,
            currency: "EUR")
        #expect(throws: StoreError.invalidAccount) { try store.saveAccount(changed) }
    }

    @Test func anyAccountCanBeRenamedAndBlankIsTheDefaultName() throws {
        let store = try storeWithAccounts()

        try store.renameAccount(bankID, to: " Revolut CHF ")
        #expect(try store.accounts().first { $0.id == bankID }?.name == "Revolut CHF")
        #expect(try store.pendingEditCount() == 1)

        try store.renameAccount(bankID, to: "  ")  // replaces the one waiting
        #expect(try store.accounts().first { $0.id == bankID }?.name == nil)
        #expect(try store.pendingEditCount() == 1)
        #expect(throws: StoreError.invalidAccount) { try store.renameAccount(UUID(), to: "X") }
    }

    @Test func onlyCashCanBeLeftUntracked() throws {
        let store = try storeWithAccounts()
        var vouchers = try store.createAccount(name: "Buoni", type: .mealVouchers, currency: "EUR")
        vouchers.isTracked = false

        #expect(throws: StoreError.invalidAccount) { try store.saveAccount(vouchers) }
    }

    @Test func countingTheCashStoresTheBalanceAndTheGap() throws {
        let store = try storeWithAccounts()
        try store.saveTypedMovement(typedCoffee("50", day: 18))
        #expect(try store.balances()[cashID] == eur("50"))

        try store.countCash(accountID: cashID, counted: eur("42.50"), baseCurrency: "EUR")

        #expect(try store.balances()[cashID] == eur("42.50"))
        let gap = try #require(
            try store.movementBlocks().first { $0.movement.description == "Conta dei contanti" })
        #expect(gap.movement.amount == eur("-7.50"))
        #expect(try store.pendingEditCount() == 3)
    }

    @Test func correctingTheBalanceOnlyAddsNoMovement() throws {
        let store = try storeWithAccounts()
        try store.saveTypedMovement(typedCoffee("50", day: 18))

        try store.countCash(
            accountID: cashID, counted: eur("42.50"), baseCurrency: "EUR",
            recordDifference: false)

        #expect(try store.balances()[cashID] == eur("42.50"))
        #expect(
            try store.movementBlocks().allSatisfy {
                $0.movement.description != "Conta dei contanti"
            }
        )
        #expect(try store.pendingEditCount() == 2)
    }

    @Test func aCountIsWhenTheBalanceWasLastSeen() throws {
        let store = try storeWithAccounts()
        #expect(try store.balanceDates()[cashID] == nil)  // never counted

        try store.countCash(accountID: cashID, counted: eur("20"), baseCurrency: "EUR")

        let seen = try #require(try store.balanceDates()[cashID])
        #expect(abs(seen.timeIntervalSinceNow) < 60)
        #expect(try store.balanceDates()[bankID] == nil)
    }

    @Test func theCashAccountHasNoNameUntilRenamed() throws {
        let store = try storeWithAccounts()

        let account = try #require(try store.accounts().first { $0.id == cashID })

        #expect(account.isManual)
        #expect(try store.balances()[bankID] == nil)  // no snapshot from the bank yet
    }
}

@Suite("Typed movements and the sync")
struct TypedMovementSyncTests {
    @Test func aCoffeeTypedOnThePhoneArrivesOnTheMac() async throws {
        let server = FakeServer()
        let phone = try LocalStore.inMemory()
        let mac = try LocalStore.inMemory()
        let phoneEngine = SyncEngine(store: phone, remote: server)
        let macEngine = SyncEngine(store: mac, remote: server)
        try await phoneEngine.sync()
        let coffee = typedCoffee()

        try phone.saveTypedMovement(coffee)
        try await phoneEngine.sync()
        try await macEngine.sync()

        #expect(try phone.pendingEditCount() == 0)
        let onMac = try #require(try mac.movementBlocks().first)
        #expect(onMac.id == coffee.id)
        #expect(onMac.movement.origin == .manual)
    }

    @Test func anEditAfterTheFirstSyncBuildsOnTheServersBlock() async throws {
        let server = FakeServer()
        let phone = try LocalStore.inMemory()
        let engine = SyncEngine(store: phone, remote: server)
        try await engine.sync()
        let coffee = typedCoffee()
        try phone.saveTypedMovement(coffee)
        try await engine.sync()

        let shown = try #require(try phone.movementBlocks().first)
        try phone.saveTypedMovement(
            try shown.editedByHand(
                account: cashAccount(), date: shown.movement.date, amount: eur("-2"),
                counterparty: "Bar", description: ""))
        let report = try await engine.sync()

        #expect(report == SyncReport(applied: 1, dropped: 0))
        #expect(await server.block(coffee.id)?.movement.amount == eur("-2"))
    }

    @Test func case4TheTypedCoffeeAndTheBanksRowBecomeOne() async throws {
        let server = FakeServer()
        await server.add(bank())
        let phone = try LocalStore.inMemory()
        let engine = SyncEngine(store: phone, remote: server)
        try await engine.sync()
        let mine = typedCoffee(on: bank(), day: 20)
        try phone.saveTypedMovement(mine)
        try await engine.sync()

        let row = await server.arriveFromBank(bankCoffee(day: 21, now: Date() + 60))
        try await engine.sync()  // pulls the row, merges, pushes the merge, ...
        try await engine.sync()  // ... and pulls what the server made of it

        let shown = try phone.movementBlocks()
        #expect(shown.map(\.id) == [mine.id])
        #expect(shown.first?.movement.counterparty == "BAR MARIO SRL")
        #expect(shown.first?.splits.first?.kind == .expense)
        #expect(await server.synced(row.id)?.deletedAt != nil)
        #expect(try phone.pendingEditCount() == 0)
    }

    @Test func aCashCountReachesTheServer() async throws {
        let server = FakeServer()
        let phone = try LocalStore.inMemory()
        let engine = SyncEngine(store: phone, remote: server)
        try await engine.sync()

        try phone.countCash(accountID: cashID, counted: eur("20"), baseCurrency: "EUR")
        try await engine.sync()

        #expect(await server.balanceCount() == 1)
        #expect(try phone.balances()[cashID] == eur("20"))
    }
}
