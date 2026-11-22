import Foundation
import Testing

@testable import SpiccioliCore

/// An expense I paid for others too, on `date`.
private func dinner(
    _ mode: Advance.Mode, paid amount: String = "-100", closedOn: CalendarDay? = nil,
    on date: CalendarDay = day(10), in category: Category? = nil
) -> MovementBlock {
    spending(
        [
            Split(
                id: UUID(), amount: eur(amount), kind: .expense, classifiedBy: .user,
                categoryID: category?.id, advance: Advance(mode: mode, closedOn: closedOn))
        ], on: date)
}

/// Money that came in from the bank, not classified by me.
private func incoming(_ amount: String, on date: CalendarDay = day(15)) -> MovementBlock {
    fromBank(amount, day: date)
}

/// A refund already matched to `expense`.
private func matched(_ amount: String, to expense: MovementBlock) -> MovementBlock {
    spending([
        Split(
            id: UUID(), amount: eur(amount), kind: .refund, classifiedBy: .user,
            allocations: [
                RefundAllocation(expenseSplitID: expense.splits[0].id, amount: eur(amount))
            ])
    ])
}

private func found(_ blocks: [MovementBlock]) -> [Suggestion] {
    Suggestions.suggestions(for: blocks, dismissed: [])
}

@Suite("Suggestions: refunds of an open advance")
struct RefundSuggestionsTests {
    @Test(arguments: [
        ("25.00", true), ("50.00", true), ("75.00", true), ("30.00", false), ("100.00", false),
    ])
    func dividedByFourWholeSharesAreAsked(_ amount: String, _ asked: Bool) {
        let expense = dinner(.equalSplit(parts: 4))
        let back = incoming(amount)

        #expect(
            found([expense, back])
                == (asked ? [Suggestion(.refund, back.id, expense.splits[0].id)] : []))
    }

    @Test func dividedByFourNotMoreThanWhatIsMissing() {
        let expense = dinner(.equalSplit(parts: 4))
        let first = matched("50", to: expense)

        #expect(found([expense, first, incoming("25.00")]).count == 1)
        #expect(found([expense, first, incoming("50.00")]).isEmpty)
    }

    @Test(arguments: [("33.33", true), ("66.67", true), ("33.40", false)])
    func dividedByThreeACentOfRounding(_ amount: String, _ asked: Bool) {
        #expect(found([dinner(.equalSplit(parts: 3)), incoming(amount)]).isEmpty == !asked)
    }

    @Test(arguments: [("60.00", true), ("30.00", false), ("61.00", false)])
    func myPartOnlyExactlyWhatIsMissing(_ amount: String, _ asked: Bool) {
        let expense = dinner(.myPart(eur("40")))

        #expect(found([expense, incoming(amount)]).isEmpty == !asked)
    }

    @Test(arguments: [
        ("20.00", day(20), true), ("20.00", day(9, month: 12), true),
        ("20.00", day(20, month: 12), false), ("120.00", day(20), false),
    ])
    func dontKnowYetAnyAmountWithinThirtyDays(
        _ amount: String, _ date: CalendarDay, _ asked: Bool
    ) {
        let expense = dinner(.unknown)

        #expect(found([expense, incoming(amount, on: date)]).isEmpty == !asked)
    }

    @Test func dontKnowYetNotMoreThanWhatDidNotComeBack() {
        let expense = dinner(.unknown)

        #expect(found([expense, matched("90", to: expense), incoming("20.00")]).isEmpty)
    }

    @Test func moneyBeforeTheExpenseIsNotAsked() {
        #expect(found([dinner(.equalSplit(parts: 4)), incoming("25.00", on: day(9))]).isEmpty)
    }

    @Test func aSettledOrClosedAdvanceIsNotAsked() {
        let settled = dinner(.equalSplit(parts: 4))
        let closed = dinner(.equalSplit(parts: 4), closedOn: day(12))

        #expect(found([settled, matched("75", to: settled), incoming("25.00")]).isEmpty)
        #expect(found([closed, incoming("25.00")]).isEmpty)
    }

    @Test func anExpenseWithoutAdvanceIsNotAsked() {
        let expense = spending(
            [Split(id: UUID(), amount: eur("-100"), kind: .expense, classifiedBy: .user)],
            on: day(10))

        #expect(found([expense, incoming("25.00")]).isEmpty)
    }

    @Test func myChoicesWinOverTheSuggestion() {
        var mine = incoming("25.00")
        mine.splits[0].classifiedBy = .user

        #expect(found([dinner(.equalSplit(parts: 4)), mine]).isEmpty)
    }

    @Test func moneyAlreadyMatchedIsNotAsked() {
        let other = dinner(.equalSplit(parts: 4), on: day(1))
        var back = incoming("25.00")
        back.splits[0].kind = .refund
        back.splits[0].allocations = [
            RefundAllocation(expenseSplitID: other.splits[0].id, amount: eur("10"))
        ]

        #expect(
            !found([other, dinner(.equalSplit(parts: 4)), back]).contains { $0.kind == .refund })
    }

    @Test func aLinkedTransferIsNotAsked() {
        var half = incoming("25.00")
        half.movement.transferWith = UUID()

        #expect(found([dinner(.equalSplit(parts: 4)), half]).isEmpty)
    }

    @Test func aSplitIncomingIsNotAsked() {
        let split = spending(
            [
                Split(id: UUID(), amount: eur("15"), kind: nil, classifiedBy: .auto),
                Split(id: UUID(), amount: eur("10"), kind: nil, classifiedBy: .auto),
            ], on: day(15))

        #expect(found([dinner(.equalSplit(parts: 4)), split]).isEmpty)
    }

    @Test func aNoIsNotAskedAgain() {
        let expense = dinner(.equalSplit(parts: 4))
        let back = incoming("25.00")
        let no = Suggestion(.refund, expense.splits[0].id, back.id).dismissed

        #expect(Suggestions.suggestions(for: [expense, back], dismissed: [no]).isEmpty)
    }

    @Test func twoOpenExpensesAreBothAsked() {
        let pizza = dinner(.equalSplit(parts: 4), on: day(5))
        let cinema = dinner(.equalSplit(parts: 2), paid: "-50", on: day(8))
        let back = incoming("25.00")

        #expect(
            Set(found([pizza, cinema, back])) == [
                Suggestion(.refund, back.id, pizza.splits[0].id),
                Suggestion(.refund, back.id, cinema.splits[0].id),
            ])
    }

    @Test func yesMakesItARefundOfMineInTheExpensesCategory() throws {
        let restaurants = category(nil, key: "restaurants")
        let expense = dinner(.equalSplit(parts: 4), in: restaurants)
        let back = incoming("25.00")
        let suggestion = Suggestion(.refund, back.id, expense.splits[0].id)

        let mutations = try #require(
            Suggestions.accept(suggestion, in: [expense, back], newID: { UUID() }))

        guard case .replaceSplits(_, let movementID, let version, let splits) = mutations.first
        else {
            Issue.record("expected replaceSplits")
            return
        }
        #expect(mutations.count == 1)
        #expect(movementID == back.id)
        #expect(version == back.splitsVersion)
        #expect(splits.map(\.kind) == [.refund])
        #expect(splits.map(\.classifiedBy) == [.user])
        #expect(splits.map(\.categoryID) == [restaurants.id])
        #expect(
            splits[0].allocations == [
                RefundAllocation(expenseSplitID: expense.splits[0].id, amount: eur("25.00"))
            ])

        let after = [expense, back.applying(mutations[0])]
        let status = Advances(after).status(
            of: expense.splits[0], in: expense.movement, baseCurrency: "EUR")
        #expect(status?.refunded == eur("25.00"))
        #expect(status?.state == .open)
        #expect(status?.missing == eur("50.00"))
        #expect(found(after).isEmpty)
    }

    @Test func yesWhenTheExpenseIsGoneDoesNothing() {
        let back = incoming("25.00")

        #expect(
            Suggestions.accept(Suggestion(.refund, back.id, UUID()), in: [back], newID: { UUID() })
                == nil)
    }

    @Test func itInvolvesTheExpenseThroughItsSplit() {
        let expense = dinner(.equalSplit(parts: 4))
        let back = incoming("25.00")
        let suggestion = Suggestion(.refund, back.id, expense.splits[0].id)

        #expect(suggestion.involves(expense))
        #expect(suggestion.involves(back))
        #expect(!suggestion.involves(incoming("25.00")))
        #expect(Suggestions.blocks(of: suggestion, in: [expense, back]).count == 2)
    }
}
