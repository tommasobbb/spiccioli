import Foundation
import Testing

@testable import SpiccioliCore

private let satispay = Account(
    id: UUID(), connectionID: nil, key: "satispay", name: "Satispay", type: .satispay,
    feed: .csv, currency: "EUR")

/// A movement from a source on `date`, arrived from the server at noon of `arrived` (UTC).
private func arrived(
    _ splits: [Split], on date: CalendarDay, review: Review = .seen, account: UUID = UUID(),
    arrived: CalendarDay? = nil
) -> MovementBlock {
    let amount = eur("\(splits.map(\.amount.amount).reduce(0, +))")
    let createdAt = (arrived ?? date).startOfDay(in: TimeZone(identifier: "UTC")!)
        .addingTimeInterval(12 * 3600)
    return MovementBlock(
        movement: Movement(
            id: UUID(), accountID: account, sourceRecordID: nil, date: date, bookingDate: date,
            amount: amount, originalAmount: nil, baseAmount: amount, counterparty: "Bar",
            description: "", title: nil, status: .booked, origin: .source, review: review,
            mergedInto: nil, transferWith: nil, createdAt: createdAt),
        splits: splits, splitsVersion: 1)
}

private func expense(_ amount: String, advance: Advance? = nil) -> Split {
    Split(
        id: UUID(), amount: eur(amount), kind: .expense, classifiedBy: .user, categoryID: nil,
        advance: advance)
}

@Suite("WeekReview: closing a week")
struct WeekReviewTests {
    /// 16–22 November 2026.
    let week = CalendarWeek(containing: day(18))
    let marco = Person(id: UUID(), name: "Marco")

    func steps(
        _ blocks: [MovementBlock], suggestions: [Suggestion] = [], accounts: [Account] = [satispay]
    ) -> [WeekReviewStep] {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        return WeekReview.steps(
            of: blocks, suggestions: suggestions, accounts: accounts, week: week,
            categories: CategoryTree([]), baseCurrency: "EUR", calendar: utc)
    }

    /// Satispay imported on Monday: its step is gone, so the others stand out.
    var imported: MovementBlock {
        arrived([expense("-1.00")], on: day(1), account: satispay.id, arrived: day(16))
    }

    @Test func onSundayTheWeekEndingTodayOtherwiseTheLastOne() {
        #expect(WeekReview.week(toCloseOn: day(22)) == week)
        #expect(WeekReview.week(toCloseOn: day(23)) == week)
        #expect(WeekReview.week(toCloseOn: day(28)) == week)
        #expect(WeekReview.week(toCloseOn: day(21)) == week.previous)
    }

    @Test func anEmptyWeekIsOnlyClosed() {
        #expect(steps([imported]).map(\.kind) == [.done])
    }

    @Test func everyStepInOrder() {
        let dinner = expense(
            "-60.00",
            advance: Advance(mode: .equalSplit(parts: 2), debtors: [Debtor(personID: marco.id)]))
        let blocks = [
            arrived([expense("-5.00")], on: day(20), review: .new),
            arrived([dinner], on: day(17)),
        ]
        let suggestion = Suggestion(.merge, UUID(), UUID())

        let result = steps(blocks, suggestions: [suggestion])

        #expect(
            result.map(\.kind) == [.inbox, .suggestions, .satispay, .openDebts, .summary, .done])
    }

    @Test func theInboxStepKeepsOlderWeeksButNotTheNextOne() {
        let lastWeek = arrived([expense("-1.00")], on: day(10), review: .new)
        let thisWeek = arrived([expense("-2.00")], on: day(22), review: .new)
        let nextWeek = arrived([expense("-3.00")], on: day(23), review: .new)

        let result = steps([lastWeek, thisWeek, nextWeek, imported])

        guard case .inbox(let inbox) = result.first else {
            Issue.record("no inbox step")
            return
        }
        #expect(inbox.map(\.id) == [thisWeek.id, lastWeek.id])
    }

    @Test func theSummaryCountsOnlyMondayToSunday() {
        let blocks = [
            arrived([expense("-10.00")], on: day(15)),
            arrived([expense("-20.00")], on: day(16)),
            arrived([expense("-30.00")], on: day(22)),
            arrived([expense("-40.00")], on: day(23)),
            imported,
        ]

        guard case .summary(let summary) = steps(blocks).first else {
            Issue.record("no summary step")
            return
        }
        #expect(summary.totalExpenses == eur("50.00"))
    }

    @Test func openAdvancesAreRemindedSettledOnesAreNot() {
        let open = expense(
            "-60.00",
            advance: Advance(mode: .equalSplit(parts: 2), debtors: [Debtor(personID: marco.id)]))
        let settled = expense("-40.00", advance: Advance(mode: .equalSplit(parts: 2)))
        let refund = Split(
            id: UUID(), amount: eur("20.00"), kind: .refund, classifiedBy: .user,
            allocations: [RefundAllocation(expenseSplitID: settled.id, amount: eur("20.00"))])
        let blocks = [
            arrived([open], on: day(2)), arrived([settled], on: day(3)),
            arrived([refund], on: day(4)), imported,
        ]

        let debts = steps(blocks).compactMap { step -> [OpenDebt]? in
            if case .openDebts(let debts) = step { return debts }
            return nil
        }

        #expect(debts.first?.map(\.personID) == [marco.id])
        #expect(debts.first?.first?.missing == eur("30.00"))
        #expect(debts.first?.first?.since == day(2))
    }

    @Test func aRefundAlreadyMatchedCountsOnlyMyShare() {
        let dinner = expense("-60.00", advance: Advance(mode: .equalSplit(parts: 2)))
        let refund = Split(
            id: UUID(), amount: eur("30.00"), kind: .refund, classifiedBy: .user,
            allocations: [RefundAllocation(expenseSplitID: dinner.id, amount: eur("30.00"))])

        let result = steps([
            arrived([dinner], on: day(17)), arrived([refund], on: day(19)), imported,
        ])

        #expect(result.map(\.kind) == [.summary, .done])
        if case .summary(let summary) = result.first {
            #expect(summary.totalExpenses == eur("30.00"))
        }
    }

    @Test func satispayIsAskedUntilAMovementArrivesSinceMonday() {
        let sunday = arrived([expense("-1.00")], on: day(15), account: satispay.id)
        let monday = arrived(
            [expense("-1.00")], on: day(15), account: satispay.id, arrived: day(23))
        let elsewhere = arrived([expense("-1.00")], on: day(1), arrived: day(17))

        #expect(steps([sunday]).map(\.kind) == [.satispay, .done])
        #expect(steps([elsewhere]).map(\.kind) == [.satispay, .done])
        #expect(steps([monday]).map(\.kind) == [.done])
    }

    @Test func itStandsOutOnSundayAndMondayOrWhenSomethingWaits() {
        let quiet: [WeekReviewStep] = [.satispay, .done]
        let waiting: [WeekReviewStep] = [.suggestions([Suggestion(.merge, UUID(), UUID())]), .done]

        #expect(WeekReview.isProminent(on: day(22), steps: quiet))
        #expect(WeekReview.isProminent(on: day(23), steps: quiet))
        #expect(!WeekReview.isProminent(on: day(25), steps: quiet))
        #expect(WeekReview.isProminent(on: day(25), steps: waiting))
    }
}
