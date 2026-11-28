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
        _ blocks: [MovementBlock], suggestions: [Suggestion] = [], accounts: [Account] = [satispay],
        window: TrackingWindow = .always, withoutSatispay: Bool = false
    ) -> [WeekReviewStep] {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        return WeekReview.steps(
            of: blocks, suggestions: suggestions, accounts: accounts, week: week,
            categories: CategoryTree([]), baseCurrency: "EUR", calendar: utc, window: window,
            withoutSatispay: withoutSatispay)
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
            result.map(\.kind) == [.satispay, .suggestions, .inbox, .openDebts, .summary, .done])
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

        guard case .summary(let spending) = steps(blocks).first else {
            Issue.record("no summary step")
            return
        }
        #expect(spending.summary.totalExpenses == eur("50.00"))
    }

    @Test func theSummaryGoesDayByDayAndLooksAtTheWeekBefore() {
        let blocks = [
            arrived([expense("-10.00")], on: day(9)),
            arrived([expense("-5.00")], on: day(15)),
            arrived([expense("-20.00")], on: day(16)),
            arrived([expense("-7.00")], on: day(16)),
            arrived([expense("-30.00")], on: day(22)),
            imported,
        ]

        guard case .summary(let spending) = steps(blocks).first else {
            Issue.record("no summary step")
            return
        }
        let zero = eur("0.00")
        #expect(
            spending.days == [eur("27.00"), zero, zero, zero, zero, zero, eur("30.00")])
        #expect(spending.previousExpenses == eur("15.00"))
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
        if case .summary(let spending) = result.first {
            #expect(spending.summary.totalExpenses == eur("30.00"))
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

    @Test func satispayIsNotAskedOnceISaidIDidNotUseIt() {
        #expect(steps([], withoutSatispay: true).map(\.kind) == [.done])
    }

    @Test func theLastSatispayArrivalIsTheLatestDayAMovementCameFromTheServer() {
        let older = arrived([expense("-1.00")], on: day(2), account: satispay.id, arrived: day(9))
        let newer = arrived([expense("-1.00")], on: day(3), account: satispay.id, arrived: day(16))
        let bank = arrived([expense("-1.00")], on: day(3), arrived: day(20))
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!

        let last = WeekReview.lastSatispayArrival(
            in: [older, newer, bank], accounts: [satispay], calendar: utc)

        #expect(last == day(16))
        #expect(WeekReview.lastSatispayArrival(in: [bank], accounts: [satispay]) == nil)
    }

    @Test func thePositionIsCountedOnThePlanMadeAtTheStart() {
        let plan: [WeekReviewStep.Kind] = [.satispay, .inbox, .summary, .done]

        #expect(WeekReview.position(of: .satispay, in: plan) == (1, 3))
        #expect(WeekReview.position(of: .inbox, in: plan) == (2, 3))
        #expect(WeekReview.position(of: .summary, in: plan) == (3, 3))
        // A suggestion arrived meanwhile: it takes the number of the step after it.
        #expect(WeekReview.position(of: .suggestions, in: plan) == (2, 3))
        #expect(WeekReview.position(of: .done, in: plan) == (3, 3))
        // Something new after the last planned step: the total grows.
        #expect(WeekReview.position(of: .openDebts, in: [.satispay, .done]) == (2, 2))
    }

    @Test func theOpenItemsAreTheMovementsAndTheSuggestions() {
        let new = arrived([expense("-5.00")], on: day(20), review: .new)
        let suggestion = Suggestion(.merge, UUID(), UUID())
        let result = steps([new], suggestions: [suggestion, Suggestion(.merge, UUID(), UUID())])

        #expect(WeekReview.openItems(in: result) == 3)
        #expect(WeekReview.openItems(in: [.satispay, .done]) == 0)
    }

    @Test func itStandsOutOnSundayAndMondayOrWhenSomethingWaits() {
        let quiet: [WeekReviewStep] = [.satispay, .done]
        let waiting: [WeekReviewStep] = [.suggestions([Suggestion(.merge, UUID(), UUID())]), .done]

        #expect(WeekReview.isProminent(on: day(22), steps: quiet))
        #expect(WeekReview.isProminent(on: day(23), steps: quiet))
        #expect(!WeekReview.isProminent(on: day(25), steps: quiet))
        #expect(WeekReview.isProminent(on: day(25), steps: waiting))
    }

    @Test func aClosedWeekNoLongerStandsOut() {
        let waiting: [WeekReviewStep] = [.suggestions([Suggestion(.merge, UUID(), UUID())]), .done]

        #expect(!WeekReview.isProminent(on: day(23), steps: waiting, closed: true))
    }

    @Test func beforeTheTrackingStartNothingIsAskedButDebtsStayOpen() {
        let fromWednesday = TrackingWindow(start: day(18))
        let dinner = expense(
            "-60.00",
            advance: Advance(mode: .equalSplit(parts: 2), debtors: [Debtor(personID: marco.id)]))
        let blocks = [
            arrived([dinner], on: day(16), review: .new),
            arrived([expense("-5.00")], on: day(17), review: .new),
            arrived([expense("-7.00")], on: day(19), review: .new),
            imported,
        ]

        let result = steps(blocks, window: fromWednesday)

        let inbox = result.compactMap { step -> [MovementBlock]? in
            if case .inbox(let blocks) = step { return blocks }
            return nil
        }
        #expect(inbox.first?.map(\.movement.date) == [day(19)])
        #expect(result.contains { $0.kind == .openDebts })
        if case .summary(let spending) = result.first(where: { $0.kind == .summary }) {
            #expect(spending.summary.totalExpenses == eur("7.00"))
        }
    }
}
