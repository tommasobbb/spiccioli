import Foundation
import Testing

@testable import SpiccioliCore

let cashAccount = Account(
    id: UUID(), connectionID: nil, key: "cash", name: nil, type: .cash, feed: .manual,
    currency: "EUR")
let bankAccount = Account(
    id: UUID(), connectionID: UUID(), name: "Conto", type: .current, feed: .bank, currency: "EUR")

func day(_ day: Int, month: Int = 11) -> CalendarDay {
    try! CalendarDay(year: 2026, month: month, day: day)
}

func typed(
    _ amount: String = "-5.00", on account: Account = cashAccount, day: CalendarDay = day(20),
    kind: SplitKind? = .expense
) -> MovementBlock {
    try! MovementBlock.typed(
        account: account, date: day, amount: eur(amount), baseCurrency: "EUR", counterparty: "Bar",
        kind: kind,
        category: nil)
}

@Suite("Typing a movement")
struct TypedMovementTests {
    @Test func aTypedMovementIsBookedSeenAndMine() throws {
        let block = typed()

        #expect(block.movement.origin == .manual)
        #expect(block.movement.status == .booked)
        #expect(block.movement.bookingDate == block.movement.date)
        #expect(block.movement.review == .seen)
        #expect(block.movement.baseAmount == block.movement.amount)
        #expect(block.splits.count == 1)
        #expect(block.splits[0].classifiedBy == .user)
        try block.movement.checkSplits(block.splits)
    }

    @Test func zeroIsNotAMovement() {
        #expect(throws: ManualMovementError.zeroAmount) {
            try MovementBlock.typed(
                account: cashAccount, date: day(20), amount: eur("0"), baseCurrency: "EUR",
                counterparty: nil,
                kind: nil, category: nil)
        }
    }

    @Test func theCategoryMustFitTheKind() {
        let salary = category("Stipendio", kind: .income)
        #expect(throws: ManualMovementError.categoryDoesNotFitKind) {
            try MovementBlock.typed(
                account: cashAccount, date: day(20), amount: eur("-5"), baseCurrency: "EUR",
                counterparty: nil,
                kind: .expense, category: salary)
        }
    }

    @Test func editingTheAmountMovesTheOnlySplitToo() throws {
        let edited = try typed("-5").editedByHand(
            account: cashAccount, date: day(21), amount: eur("-6.50"), counterparty: "Bar",
            description: "")

        #expect(edited.splits.map(\.amount) == [eur("-6.50")])
        #expect(edited.movement.review == .seen)
        try edited.movement.checkSplits(edited.splits)
    }

    @Test func aBankMovementIsNotEditedByHand() {
        #expect(throws: ManualMovementError.notEditable) {
            try coffee().editedByHand(
                account: bankAccount, date: day(20), amount: eur("-1"), counterparty: nil,
                description: "")
        }
    }
}

@Suite("Rule 1 after the amount changes")
struct RealignTests {
    @Test func aSingleSplitFollowsSilently() {
        let (splits, needsReview) = coffee(amount: "-100").realigned(to: eur("-104"))

        #expect(splits.map(\.amount) == [eur("-104")])
        #expect(!needsReview)
    }

    @Test func severalSplitsPutTheDifferenceOnTheLargestAndAskForALook() {
        var block = coffee(amount: "-100")
        block.splits = [split("-75"), split("-25")]

        let (splits, needsReview) = block.realigned(to: eur("-104"))

        #expect(splits.map(\.amount) == [eur("-79"), eur("-25")])
        #expect(needsReview)
    }

    @Test func nothingChangesWhenTheyAlreadyAddUp() {
        let block = coffee(amount: "-100")

        #expect(block.realigned(to: eur("-100")).splits == block.splits)
    }
}

@Suite("Balances (rule 4)")
struct BalanceTests {
    func snapshot(
        _ amount: String, on account: Account, at day: CalendarDay, type: BalanceType = .booked,
        currency: String = "EUR"
    ) -> BalanceSnapshot {
        BalanceSnapshot(
            id: UUID(), accountID: account.id,
            amount: try! Money(parsing: amount, currency: currency), type: type,
            observedAt: day.startOfDay().addingTimeInterval(18 * 3600))
    }

    func booked(_ amount: String, on account: Account, booked: CalendarDay?) -> Movement {
        var block = coffee(amount: amount)
        block.movement = Movement(
            id: UUID(), accountID: account.id, sourceRecordID: UUID(), date: day(1),
            bookingDate: booked, amount: eur(amount), originalAmount: nil, baseAmount: eur(amount),
            counterparty: nil, description: "", title: nil,
            status: booked == nil ? .pending : .booked, origin: .source, review: .new,
            mergedInto: nil, transferWith: nil, createdAt: Date())
        return block.movement
    }

    @Test func lastSnapshotPlusWhatWasBookedAfter() {
        let balance = Balances.balance(
            of: bankAccount,
            snapshots: [
                snapshot("1000", on: bankAccount, at: day(10)),
                snapshot("900", on: bankAccount, at: day(15)),
            ],
            movements: [
                booked("-50", on: bankAccount, booked: day(15)),  // already in the snapshot
                booked("-20", on: bankAccount, booked: day(16)),
                booked("-7", on: bankAccount, booked: nil),  // pending: not yet
                booked("-1", on: cashAccount, booked: day(16)),  // another account
            ])

        #expect(balance == eur("880"))
    }

    @Test func aManualAccountWithoutSnapshotsStartsFromZero() {
        let balance = Balances.balance(
            of: cashAccount, snapshots: [], movements: [typed("50").movement, typed("-5").movement])

        #expect(balance == eur("45"))
    }

    @Test func aBankAccountWithoutSnapshotsHasNoBalance() {
        #expect(Balances.balance(of: bankAccount, snapshots: [], movements: []) == nil)
    }

    @Test func onlyAnAvailableBalanceIsShownAsItIs() {
        let snapshots = [
            snapshot("700", on: bankAccount, at: day(10), type: .available),
            snapshot("691.37", on: bankAccount, at: day(15), type: .available),
        ]
        let balance = Balances.balance(
            of: bankAccount, snapshots: snapshots,
            movements: [booked("-20", on: bankAccount, booked: day(16))])  // was pending in it

        #expect(balance == eur("691.37"))
        #expect(
            Balances.lastObserved(of: bankAccount, snapshots: snapshots)
                == snapshots[1].observedAt)
    }

    @Test func aBookedBalanceWinsOverANewerAvailableOne() {
        let balance = Balances.balance(
            of: bankAccount,
            snapshots: [
                snapshot("900", on: bankAccount, at: day(15)),
                snapshot("950", on: bankAccount, at: day(20), type: .available),
            ],
            movements: [booked("-20", on: bankAccount, booked: day(16))])

        #expect(balance == eur("880"))
    }

    @Test func anAvailableBalanceInAnotherCurrencyIsNotTheAccounts() {
        let snapshots = [
            snapshot("0", on: bankAccount, at: day(15), type: .available, currency: "USD")
        ]

        #expect(Balances.balance(of: bankAccount, snapshots: snapshots, movements: []) == nil)
        #expect(Balances.lastObserved(of: bankAccount, snapshots: snapshots) == nil)
    }

    @Test func lastObservedIsTheLatestBookedSnapshot() {
        let latest = snapshot("900", on: bankAccount, at: day(15))
        let available = snapshot("950", on: bankAccount, at: day(20), type: .available)
        let observed = Balances.lastObserved(
            of: bankAccount,
            snapshots: [
                snapshot("1000", on: bankAccount, at: day(10)), latest, available,
                snapshot("5", on: cashAccount, at: day(25)),
            ])

        #expect(observed == latest.observedAt)
    }

    @Test func neverObservedWithoutSnapshots() {
        #expect(Balances.lastObserved(of: cashAccount, snapshots: []) == nil)
    }
}

@Suite("The total of the balances")
struct BalanceTotalTests {
    func money(_ amount: String, _ currency: String) -> Money {
        try! Money(parsing: amount, currency: currency)
    }

    @Test func onlyEuroAddsUp() throws {
        let total = try Balances.total([eur("880"), eur("45.50"), eur("-10")], in: "EUR")

        #expect(total.base == eur("915.50"))
        #expect(total.others.isEmpty)
    }

    @Test func otherCurrenciesStayApartSortedByCode() throws {
        let total = try Balances.total(
            [eur("100"), money("120", "GBP"), money("30", "CHF"), money("5", "GBP")], in: "EUR")

        #expect(total.base == eur("100"))
        #expect(total.others == [money("30", "CHF"), money("125", "GBP")])
    }

    @Test func noAccountsIsZero() throws {
        let total = try Balances.total([], in: "EUR")

        #expect(total.base == eur("0"))
        #expect(total.others.isEmpty)
    }
}

@Suite("Counting the cash")
struct CashCountTests {
    @Test func lessThanExpectedBecomesAnExpense() throws {
        let count = try CashCount(
            account: cashAccount, counted: eur("30"), expected: eur("42.50"), baseCurrency: "EUR",
            today: day(21))

        #expect(count.snapshot.amount == eur("30"))
        let difference = try #require(count.difference)
        #expect(difference.movement.amount == eur("-12.50"))
        #expect(difference.splits.first?.kind == .expense)
        #expect(difference.movement.accountID == cashAccount.id)
    }

    @Test func moreThanExpectedIsLeftToClassify() throws {
        let count = try CashCount(
            account: cashAccount, counted: eur("50"), expected: eur("40"), baseCurrency: "EUR",
            today: day(21))

        #expect(count.difference?.movement.amount == eur("10"))
        #expect(count.difference?.splits.first?.kind == nil)
    }

    @Test func correctingTheBalanceOnlyRecordsNoMovement() throws {
        let count = try CashCount(
            account: cashAccount, counted: eur("38.50"), expected: eur("45"),
            baseCurrency: "EUR", recordDifference: false, today: day(21))

        #expect(count.snapshot.amount == eur("38.50"))
        #expect(count.difference == nil)
        let after = Balances.balance(of: cashAccount, snapshots: [count.snapshot], movements: [])
        #expect(after == eur("38.50"))
    }

    @Test(arguments: [
        ("38.50", "45", CashCount.Gap.missing(eur("6.50"))),
        ("50", "40", .extra(eur("10"))),
        ("40", "40.00", .matches),
    ])
    func theGapSaysWhatIsMissingOrExtra(counted: String, expected: String, gap: CashCount.Gap) {
        #expect(CashCount.Gap(counted: eur(counted), expected: eur(expected)) == gap)
    }

    @Test func withoutAnExpectedBalanceTheCountMatches() {
        #expect(CashCount.Gap(counted: eur("20"), expected: nil) == .matches)
    }

    @Test func anExactCountOnlyStoresTheBalance() throws {
        let count = try CashCount(
            account: cashAccount, counted: eur("40"), expected: eur("40"), baseCurrency: "EUR",
            today: day(21))

        #expect(count.difference == nil)
    }

    @Test func theCountIsTheBalanceRightAfter() throws {
        let earlier = typed("40", day: day(18))
        let expected = Balances.balance(
            of: cashAccount, snapshots: [], movements: [earlier.movement])
        let count = try CashCount(
            account: cashAccount, counted: eur("31"), expected: expected, baseCurrency: "EUR",
            now: day(21).startOfDay().addingTimeInterval(3600 * 20), today: day(21))

        let after = Balances.balance(
            of: cashAccount, snapshots: [count.snapshot],
            movements: [earlier.movement, try #require(count.difference).movement])

        #expect(after == eur("31"))
    }

    @Test func onlyManualAccountsAreCounted() {
        #expect(throws: ManualMovementError.notEditable) {
            try CashCount(
                account: bankAccount, counted: eur("1"), expected: nil, baseCurrency: "EUR",
                today: day(21))
        }
    }
}
