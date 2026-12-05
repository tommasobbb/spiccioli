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

@Suite("Transfers to a wallet the bank feeds")
struct WalletTransfersTests {
    /// The card's −30 € as a transfer to PayPal, what "yes" to the funding makes.
    func topUp(_ amount: String = "-30.00") -> MovementBlock {
        var card = cardPayment(amount)
        card.splits[0].kind = .transfer
        card.splits[0].classifiedBy = .user
        card.splits[0].transferAccountID = paypalAccount.id
        return card
    }

    @Test func aCardTopUpPutsTheMoneyOnPayPal() throws {
        let card = topUp()

        let half = try #require(
            Transfers.halves(for: [card], accounts: fundingAccounts).values.first)

        #expect(half.movement.accountID == paypalAccount.id)
        #expect(half.movement.amount == eur("30.00"))  // in euro: PayPal's currency is XXX
        #expect(half.movement.baseAmount == eur("30.00"))
        #expect(half.movement.transferWith == card.id)
        #expect(half.splits.map(\.transferAccountID) == [bankAccount.id])
    }

    @Test func moneyComingFromPayPalGetsNoHalf() {
        // A withdrawal from PayPal to the bank: PayPal reports its side.
        var into = fromBank("30.00")
        into.splits[0].kind = .transfer
        into.splits[0].transferAccountID = paypalAccount.id

        #expect(Transfers.halves(for: [into], accounts: fundingAccounts).isEmpty)
    }

    @Test func noHalfWhenPayPalAlreadyReportedIt() {
        var linked = topUp()
        linked.movement.transferWith = UUID()

        #expect(Transfers.halves(for: [linked], accounts: fundingAccounts).isEmpty)
    }

    @Test func theHalfStaysOnceLinkedToIt() {
        let card = topUp()
        let half = Transfers.halves(for: [card], accounts: fundingAccounts).values.first!
        var linked = card
        linked.movement.transferWith = half.id

        let mutations = Transfers.mutations(
            for: [linked, half], accounts: fundingAccounts, newID: UUID.init)

        #expect(mutations.isEmpty)
    }

    @Test func theHalfGoesWhenIChangeMyMind() {
        let card = topUp()
        let half = Transfers.halves(for: [card], accounts: fundingAccounts).values.first!
        var expense = card
        expense.splits[0].kind = .expense
        expense.splits[0].transferAccountID = nil

        let mutations = Transfers.mutations(
            for: [expense, half], accounts: fundingAccounts, newID: UUID.init)

        guard case .deleteMovement(_, let id) = mutations.first, mutations.count == 1 else {
            Issue.record("expected the half deleted")
            return
        }
        #expect(id == half.id)
    }

    @Test func noHalfOnPayPalInAnotherCurrency() {
        // A card in dollars (its value in euro is 27 €): PayPal would get dollars.
        let dollars = topUp()
        let m = dollars.movement
        var card = dollars
        card.movement = Movement(
            id: m.id, accountID: m.accountID, sourceRecordID: m.sourceRecordID, date: m.date,
            bookingDate: m.bookingDate, amount: usd("-30.00"), originalAmount: nil,
            baseAmount: eur("-27.00"), counterparty: m.counterparty, description: m.description,
            title: nil, status: .booked, origin: .source, review: .new, mergedInto: nil,
            transferWith: nil, createdAt: m.createdAt)
        card.splits[0].amount = usd("-30.00")

        #expect(Transfers.halves(for: [card], accounts: fundingAccounts).isEmpty)
    }

    @Test func case3PayPalPaidByCardCountsTheExpenseOnce() throws {
        // −30 € on the card, −30 € to the shop on PayPal. Yes to "Pagato con PayPal?", then the
        // half: the summary counts 30 €, PayPal's balance does not move.
        let food = category(nil, key: "food")
        let card = cardPayment()
        var shop = shopOnPayPal()
        shop.splits[0].kind = .expense
        shop.splits[0].classifiedBy = .user
        shop.splits[0].categoryID = food.id
        let suggestion = try #require(
            Suggestions.suggestions(for: [card, shop], dismissed: [], accounts: fundingAccounts)
                .first)

        let yes = try #require(
            Suggestions.accept(
                suggestion, in: [card, shop], accounts: fundingAccounts, newID: UUID.init))
        let answered = yes.reduce(card) { $0.applying($1) }
        let halves = upserts(
            Transfers.mutations(for: [answered, shop], accounts: fundingAccounts, newID: UUID.init))
        let blocks = [answered, shop] + halves

        #expect(halves.count == 1)
        let november = CalendarMonth(containing: day(1))
        let summary = Summary.spending(
            of: blocks, in: november, categories: CategoryTree([food]), baseCurrency: "EUR")
        #expect(summary.totalExpenses == eur("30.00"))
        #expect(summary.unclassified == eur("0"))
        // PayPal said 50 € before both (in euro: its own currency is XXX).
        let before = BalanceSnapshot(
            id: UUID(), accountID: paypalAccount.id, amount: eur("50.00"), type: .booked,
            observedAt: Date(timeIntervalSince1970: 0))
        let paypal = Balances.balance(
            of: paypalAccount, snapshots: [before], movements: blocks.map(\.movement))
        #expect(paypal?.amount == 50)
        #expect(
            Suggestions.suggestions(for: blocks, dismissed: [], accounts: fundingAccounts).isEmpty)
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

/// A 100 $ withdrawal abroad from the euro account, −92,30 €, all of it to the dollar cash.
/// `original`: what the bank says came out of the ATM.
func abroad(original: Money? = usd("-100.00"), arrived: Decimal? = nil) -> MovementBlock {
    MovementBlock(
        movement: Movement(
            id: UUID.v7(), accountID: bankAccount.id, sourceRecordID: UUID(), date: day(21),
            bookingDate: day(21), amount: eur("-92.30"), originalAmount: original,
            baseAmount: eur("-92.30"), counterparty: "ATM NEW YORK", description: "",
            title: nil, status: .booked, origin: .source, review: .new, mergedInto: nil,
            transferWith: nil, createdAt: Date(timeIntervalSince1970: 0)),
        splits: [
            Split(
                id: UUID(), amount: eur("-92.30"), kind: .transfer, classifiedBy: .user,
                transferAccountID: dollarCash.id, transferAmount: arrived)
        ], splitsVersion: 1)
}

@Suite("Transfers between two currencies")
struct TransfersBetweenCurrenciesTests {
    let accounts = [bankAccount, dollarCash]

    @Test func theHalfIsWhatArrivedWorthWhatLeft() throws {
        let atm = abroad(arrived: 100)

        let half = try #require(Transfers.halves(for: [atm], accounts: accounts).values.first)

        #expect(half.movement.accountID == dollarCash.id)
        #expect(half.movement.amount == usd("100.00"))
        #expect(half.movement.baseAmount == eur("92.30"))  // not the ECB's: what it cost
        #expect(half.splits.map(\.amount) == [usd("100.00")])
        #expect(half.splits.map(\.transferAccountID) == [bankAccount.id])
    }

    @Test func untilISayWhatArrivedTheCashDoesNotMove() {
        #expect(Transfers.halves(for: [abroad()], accounts: accounts).isEmpty)
    }

    @Test func whatArrivedWithTheWrongSignGeneratesNothing() {
        for arrived: Decimal in [-100, 0] {
            #expect(
                Transfers.halves(for: [abroad(arrived: arrived)], accounts: accounts).isEmpty)
        }
    }

    @Test func inTheSameCurrencyTheHalfIsTheOppositeAmount() throws {
        var atm = abroad(arrived: 100)
        atm.splits[0].transferAccountID = cashAccount.id

        let half = try #require(
            Transfers.halves(for: [atm], accounts: [bankAccount, cashAccount]).values.first)

        #expect(half.movement.amount == eur("92.30"))
    }

    @Test func theHalfFollowsTheValueWhenTheBankChangesIt() throws {
        let atm = abroad(arrived: 100)
        let half = try #require(Transfers.halves(for: [atm], accounts: accounts).values.first)
        let m = atm.movement
        var settled = atm  // the bank settles it at another value, same amount in dollars
        settled.movement = Movement(
            id: m.id, accountID: m.accountID, sourceRecordID: m.sourceRecordID, date: m.date,
            bookingDate: m.bookingDate, amount: m.amount, originalAmount: m.originalAmount,
            baseAmount: eur("-93.00"), counterparty: m.counterparty, description: m.description,
            title: nil, status: .booked, origin: .source, review: .new, mergedInto: nil,
            transferWith: nil, createdAt: m.createdAt)

        let changed = upserts(
            Transfers.mutations(for: [settled, half], accounts: accounts, newID: UUID.init))

        #expect(changed.map(\.movement.baseAmount) == [eur("93.00")])
    }

    @Test func onlyAManualAccountInAnotherCurrencyAsksWhatArrived() {
        let movement = abroad().movement

        #expect(Transfers.asksWhatArrived(on: dollarCash, from: movement))
        #expect(!Transfers.asksWhatArrived(on: cashAccount, from: movement))
        #expect(!Transfers.asksWhatArrived(on: dollarPocket, from: movement))  // its half says it
    }

    @Test func theBankSuggestsWhatArrived() {
        #expect(Transfers.suggestedAmount(for: abroad(), to: dollarCash) == usd("100.00"))
    }

    @Test func nothingIsSuggestedWithoutTheReceiptsAmount() {
        #expect(Transfers.suggestedAmount(for: abroad(original: nil), to: dollarCash) == nil)
    }

    @Test func nothingIsSuggestedInTheMovementsCurrency() {
        #expect(Transfers.suggestedAmount(for: abroad(), to: cashAccount) == nil)
    }

    @Test func nothingIsSuggestedTowardABankAccount() {
        #expect(Transfers.suggestedAmount(for: abroad(), to: dollarPocket) == nil)
    }

    @Test func nothingIsSuggestedForSeveralSplits() {
        var atm = abroad()  // 90 € to the cash and 2,30 € of fee: how much of the 100 $?
        atm.splits = [
            Split(
                id: UUID(), amount: eur("-90.00"), kind: .transfer, classifiedBy: .user,
                transferAccountID: dollarCash.id),
            Split(id: UUID(), amount: eur("-2.30"), kind: .expense, classifiedBy: .user),
        ]

        #expect(Transfers.suggestedAmount(for: atm, to: dollarCash) == nil)
    }

    @Test func aTransferRuleWritesInWhatArrived() throws {
        var atm = abroad()
        atm.splits[0].kind = nil
        atm.splits[0].classifiedBy = .auto
        atm.splits[0].transferAccountID = nil
        let rule = Rule(
            id: UUID(), position: 0, text: "ATM", kind: .transfer,
            transferAccountID: dollarCash.id)
        let engine = RuleEngine(rules: [rule], categories: [])

        let mutations = engine.mutations(for: [atm], accounts: accounts, newID: UUID.init)

        guard case .replaceSplits(_, _, _, let splits) = try #require(mutations.first) else {
            Issue.record("expected the splits")
            return
        }
        #expect(splits.map(\.transferAmount) == [100])
    }

    @Test func notATransferAnyMoreForgetsWhatArrived() throws {
        let atm = abroad(arrived: 100)

        let splits = try atm.classified(as: .expense, category: nil)

        #expect(splits.map(\.transferAmount) == [nil])
    }
}
