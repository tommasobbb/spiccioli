import Foundation
import Testing

@testable import SpiccioliCore

let revolutAccount = Account(
    id: UUID(), connectionID: UUID(), name: "Revolut", type: .current, feed: .bank,
    currency: "EUR")

func kinds(_ suggestions: [Suggestion]) -> [SuggestionKind] { suggestions.map(\.kind) }

@Suite("Suggestions: merges the app is not sure about")
struct MergeSuggestionTests {
    @Test func twoCandidatesAreAskedAbout() {
        let mine = typed("-5.00", on: bankAccount, day: day(20))
        let monday = fromBank(day: day(20))
        let tuesday = fromBank(day: day(21))

        let found = Suggestions.suggestions(for: [mine, monday, tuesday], dismissed: [])

        #expect(
            Set(found) == [
                Suggestion(.merge, mine.id, monday.id), Suggestion(.merge, mine.id, tuesday.id),
            ])
    }

    @Test(arguments: [("-33.00", true), ("-36.00", true), ("-40.00", false), ("33.00", false)])
    func aTipIsCloseEnough(_ bankAmount: String, _ asked: Bool) {
        // A 30 € dinner I typed; the bank says what it really was.
        let mine = typed("-30.00", on: bankAccount, day: day(20))
        let bank = fromBank(bankAmount, day: day(21))

        #expect(Suggestions.suggestions(for: [mine, bank], dismissed: []).isEmpty == !asked)
    }

    @Test func tooManyDaysApartIsNotAsked() {
        let mine = typed("-33.00", on: bankAccount, day: day(20))

        #expect(
            Suggestions.suggestions(for: [mine, fromBank("-30.00", day: day(24))], dismissed: [])
                .isEmpty)
    }

    @Test func aMergeTheAppMakesOnItsOwnIsNotAsked() {
        let mine = typed("-5.00", on: bankAccount, day: day(20))

        #expect(
            Suggestions.suggestions(for: [mine, fromBank(day: day(21))], dismissed: []).isEmpty)
    }

    @Test func whenBothCarryMyMeaningItIsAsked() {
        let mine = typed("-5.00", on: bankAccount, day: day(20))
        var bank = fromBank(day: day(20))
        bank.splits[0].classifiedBy = .user

        #expect(kinds(Suggestions.suggestions(for: [mine, bank], dismissed: [])) == [.merge])
    }

    @Test func aNoIsNotAskedAgain() {
        let mine = typed("-30.00", on: bankAccount, day: day(20))
        let bank = fromBank("-33.00", day: day(21))
        let no = Suggestion(.merge, bank.id, mine.id).dismissed

        #expect(Suggestions.suggestions(for: [mine, bank], dismissed: [no]).isEmpty)
    }

    @Test func everyDeviceGivesTheSameNoTheSameID() {
        let (x, y) = (UUID(), UUID())

        #expect(Suggestion(.merge, x, y) == Suggestion(.merge, y, x))
        #expect(Suggestion(.merge, x, y).id == Suggestion(.merge, y, x).id)
        #expect(Suggestion(.merge, x, y).id != Suggestion(.transfer, x, y).id)
        #expect(Suggestion(.merge, x, y).a.uuidString < Suggestion(.merge, x, y).b.uuidString)
    }

    @Test func yesToADinnerWithTheTipTakesTheBanksAmount() throws {
        // I typed it first: my movement survives, the server gives it the bank's 33 €,
        // and my split follows (rule 1).
        let mine = typed("-30.00", on: bankAccount, day: day(20))
        let bank = fromBank("-33.00", day: day(21), id: UUID.v7(now: Date() + 60))

        let mutations = try #require(
            Suggestions.accept(
                Suggestion(.merge, mine.id, bank.id), in: [mine, bank], newID: { UUID.v7() }))

        #expect(merges(mutations).map(\.survivor) == [mine.id])
        guard case .replaceSplits(_, let movementID, _, let splits) = mutations.last else {
            Issue.record("expected my split to follow the bank's amount")
            return
        }
        #expect(movementID == mine.id)
        #expect(splits.map(\.amount) == [eur("-33.00")])
        #expect(splits.map(\.id) == mine.splits.map(\.id))
    }

    @Test func yesWhenTheBankCameFirstCarriesMyMeaningAtItsAmount() throws {
        let bank = fromBank("-33.00", day: day(20), id: UUID.v7(now: Date() - 60))
        let mine = typed("-30.00", on: bankAccount, day: day(20))

        let mutations = try #require(
            Suggestions.accept(
                Suggestion(.merge, mine.id, bank.id), in: [bank, mine], newID: { UUID.v7() }))

        #expect(merges(mutations).map(\.survivor) == [bank.id])
        guard case .replaceSplits(_, let movementID, _, let splits) = mutations.last else {
            Issue.record("expected my meaning on the bank's movement")
            return
        }
        #expect(movementID == bank.id)
        #expect(splits.map(\.amount) == [eur("-33.00")])
        #expect(splits.map(\.kind) == [.expense])
        try bank.movement.checkSplits(splits)
    }

    @Test func aNoIsADismissedSuggestion() {
        let suggestion = Suggestion(.merge, UUID(), UUID())

        guard case .dismissSuggestion(_, let no) = Suggestions.dismiss(suggestion, newID: UUID.init)
        else {
            Issue.record("expected a dismissal")
            return
        }
        #expect(no == suggestion.dismissed)
        #expect(Suggestion(no) == suggestion)
    }
}

@Suite("Suggestions: two halves of a transfer")
struct TransferSuggestionTests {
    /// A top-up of Revolut from the bank: −100 € on one, +100 € on the other.
    let out = fromBank("-100.00", day: day(20))
    let into = fromBank("100.00", on: revolutAccount, day: day(21))

    @Test func aTopUpIsAskedAbout() {
        #expect(
            Suggestions.suggestions(for: [out, into], dismissed: [])
                == [Suggestion(.transfer, out.id, into.id)])
    }

    @Test func theSameAccountOrDifferentAmountsAreNotAsked() {
        let back = fromBank("100.00", day: day(21))
        let less = fromBank("99.00", on: revolutAccount, day: day(21))

        #expect(Suggestions.suggestions(for: [out, back], dismissed: []).isEmpty)
        #expect(Suggestions.suggestions(for: [out, less], dismissed: []).isEmpty)
    }

    /// Dollars into the dollar pocket on day 21, worth `base` euros at the ECB's.
    func dollarsIn(_ amount: String, worth base: String) -> MovementBlock {
        let block = fromBank(amount, on: dollarPocket, day: day(21))
        let m = block.movement
        var dollars = block
        dollars.movement = Movement(
            id: m.id, accountID: m.accountID, sourceRecordID: m.sourceRecordID, date: m.date,
            bookingDate: m.bookingDate, amount: usd(amount), originalAmount: nil,
            baseAmount: eur(base), counterparty: m.counterparty, description: m.description,
            title: nil, status: m.status, origin: m.origin, review: m.review, mergedInto: nil,
            transferWith: nil, createdAt: m.createdAt)
        dollars.splits = [Split(id: UUID(), amount: usd(amount), kind: nil, classifiedBy: .auto)]
        return dollars
    }

    @Test(arguments: [("108.10", "98.00", true), ("108.10", "95.00", false)])
    func betweenCurrenciesTheValuesMayDifferALittle(_ amount: String, _ base: String, _ asked: Bool)
    {
        // 100 € out; the dollars are worth 2% less at the ECB's (asked), or 5% (not asked).
        let dollars = dollarsIn(amount, worth: base)

        let found = Suggestions.suggestions(for: [out, dollars], dismissed: [])

        #expect(kinds(found) == (asked ? [.transfer] : []))
    }

    @Test func betweenCurrenciesTheMoneyStillGoesOppositeWays() {
        let dollars = dollarsIn("-108.10", worth: "-98.00")

        #expect(Suggestions.suggestions(for: [out, dollars], dismissed: []).isEmpty)
    }

    @Test func aHalfAlreadyLinkedOrClassifiedOtherwiseIsNotAsked() {
        var linked = into
        linked.movement.transferWith = UUID()
        var income = into
        income.splits[0].kind = .income
        income.splits[0].classifiedBy = .user

        #expect(Suggestions.suggestions(for: [out, linked], dismissed: []).isEmpty)
        #expect(Suggestions.suggestions(for: [out, income], dismissed: []).isEmpty)
    }

    @Test func aTransferISaidGoesThereIsStillAsked() {
        var said = out
        said.splits[0].kind = .transfer
        said.splits[0].classifiedBy = .user
        said.splits[0].transferAccountID = revolutAccount.id

        #expect(kinds(Suggestions.suggestions(for: [said, into], dismissed: [])) == [.transfer])
    }

    @Test func yesLinksTheHalvesAndMakesBothTransfers() throws {
        let mutations = try #require(
            Suggestions.accept(
                Suggestion(.transfer, out.id, into.id), in: [out, into], newID: { UUID.v7() }))

        guard case .linkTransfer(_, let a, let b) = mutations.first else {
            Issue.record("expected the link first")
            return
        }
        #expect(Set([a, b]) == [out.id, into.id])
        let replaced = mutations.compactMap { mutation -> (UUID, Split)? in
            guard case .replaceSplits(_, let id, _, let splits) = mutation else { return nil }
            return (id, splits[0])
        }
        let byMovement = Dictionary(uniqueKeysWithValues: replaced)
        #expect(byMovement[out.id]?.transferAccountID == revolutAccount.id)
        #expect(byMovement[into.id]?.transferAccountID == bankAccount.id)
        #expect(byMovement.values.allSatisfy { $0.kind == .transfer && $0.classifiedBy == .user })
    }

    @Test func linkingShowsOnBothBlocks() {
        let link = Mutation.linkTransfer(id: UUID(), a: out.id, b: into.id)

        #expect(out.applying(link).movement.transferWith == into.id)
        #expect(into.applying(link).movement.transferWith == out.id)
        #expect(fromBank().applying(link).movement.transferWith == nil)
    }
}

/// PayPal through Enable Banking: a wallet with no currency of its own.
let paypalAccount = Account(
    id: UUID(), connectionID: UUID(), name: "PayPal", type: .wallet, feed: .bank, currency: "XXX")

/// Case 3: a 30 € purchase on PayPal paid by card arrives as two outflows.
func cardPayment(_ amount: String = "-30.00", day: CalendarDay = day(20)) -> MovementBlock {
    fromBank(amount, on: bankAccount, day: day)
}

func shopOnPayPal(_ amount: String = "-30.00", day: CalendarDay = day(21)) -> MovementBlock {
    fromBank(amount, on: paypalAccount, day: day)
}

let fundingAccounts = [cashAccount, bankAccount, paypalAccount]

@Suite("Suggestions: PayPal paid by card")
struct FundingSuggestionTests {
    let card = cardPayment()
    let shop = shopOnPayPal()

    func found(_ blocks: [MovementBlock], accounts: [Account] = fundingAccounts) -> [Suggestion] {
        Suggestions.suggestions(for: blocks, dismissed: [], accounts: accounts)
    }

    @Test func theCardAndTheShopOnPayPalAreAskedAbout() {
        #expect(found([card, shop]) == [Suggestion(.funding, card.id, shop.id)])
    }

    @Test func notWithoutKnowingTheAccounts() {
        #expect(found([card, shop], accounts: []).isEmpty)
    }

    @Test func notForADifferentAmountOrTooManyDaysApart() {
        #expect(found([cardPayment("-30.01"), shop]).isEmpty)
        #expect(found([cardPayment(day: day(25)), shop]).isEmpty)
    }

    @Test func notWhenISaidTheCardWasAnExpense() {
        var said = card
        said.splits[0].kind = .expense
        said.splits[0].classifiedBy = .user

        #expect(found([said, shop]).isEmpty)
    }

    @Test func notWhenTheCardAlreadyGoesToPayPal() {
        // A rule said so: the half is generated without asking.
        var ruled = card
        ruled.splits[0].kind = .transfer
        ruled.splits[0].transferAccountID = paypalAccount.id

        #expect(found([ruled, shop]).isEmpty)
    }

    @Test func notBetweenTwoWalletsOrTwoAccountsThatAreNot() {
        let other = Account(
            id: UUID(), connectionID: UUID(), name: "Satispay", type: .wallet, feed: .bank,
            currency: "EUR")
        let onOther = fromBank("-30.00", on: other, day: day(20))

        #expect(found([onOther, shop], accounts: fundingAccounts + [other]).isEmpty)
        #expect(found([card, fromBank("-30.00", on: revolutAccount, day: day(21))]).isEmpty)
    }

    @Test func aNoHidesIt() {
        let no = Suggestion(.funding, shop.id, card.id).dismissed

        #expect(
            Suggestions.suggestions(for: [card, shop], dismissed: [no], accounts: fundingAccounts)
                .isEmpty)
    }

    @Test func yesMakesTheCardATransferToPayPal() throws {
        let mutations = try #require(
            Suggestions.accept(
                Suggestion(.funding, shop.id, card.id), in: [card, shop],
                accounts: fundingAccounts, newID: { UUID.v7() }))

        guard case .replaceSplits(_, let movementID, let base, let splits) = mutations.first,
            mutations.count == 1
        else {
            Issue.record("expected one replaceSplits")
            return
        }
        #expect(movementID == card.id)
        #expect(base == card.splitsVersion)
        #expect(splits.map(\.id) == card.splits.map(\.id))
        #expect(splits.map(\.kind) == [.transfer])
        #expect(splits.map(\.transferAccountID) == [paypalAccount.id])
        #expect(splits.map(\.classifiedBy) == [.user])
    }
}
