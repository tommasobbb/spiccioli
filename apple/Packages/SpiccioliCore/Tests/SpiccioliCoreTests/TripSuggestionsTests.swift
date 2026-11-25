import Foundation
import Testing

@testable import SpiccioliCore

@Suite("TripSuggestions: payments in another currency proposed as a new event")
struct TripSuggestionsTests {
    let today = day(20, month: 3)

    /// A payment of 10 € worth, on a dollar account, or on a euro card that paid in `original`.
    func paid(
        on date: CalendarDay, in currency: String = "USD", original: String? = nil,
        kind: SplitKind = .expense, event: UUID? = nil, origin: Origin = .source,
        mergedInto: UUID? = nil
    ) -> MovementBlock {
        let amount = try! Money(-12, currency: currency)
        let split = Split(
            id: UUID(), amount: amount, kind: kind, classifiedBy: .auto, eventID: event)
        return MovementBlock(
            movement: Movement(
                id: UUID.v7(), accountID: UUID(), sourceRecordID: nil, date: date,
                bookingDate: date, amount: amount,
                originalAmount: original.map { try! Money(-11, currency: $0) },
                baseAmount: eur("-10"), counterparty: "Shop", description: "", title: nil,
                status: .booked, origin: origin, review: .seen, mergedInto: mergedInto,
                transferWith: nil, createdAt: Date(timeIntervalSince1970: 0)),
            splits: [split], splitsVersion: 1)
    }

    func trip(_ days: [Int], in currency: String = "USD") -> [MovementBlock] {
        days.map { paid(on: day($0, month: 3), in: currency) }
    }

    func candidates(
        _ blocks: [MovementBlock], events: [Event] = [], dismissed: [DismissedSuggestion] = []
    ) -> [TripProposal] {
        TripSuggestions.candidates(
            in: blocks, events: events, baseCurrency: "EUR", dismissed: dismissed, today: today)
    }

    // MARK: Which payments

    @Test func threePaymentsOnADollarAccountAreATrip() {
        let payments = trip([3, 4, 6])

        let found = candidates(payments)

        #expect(found.count == 1)
        #expect(found[0].currency == "USD")
        #expect(found[0].firstDay == day(3, month: 3))
        #expect(found[0].lastDay == day(6, month: 3))
        #expect(found[0].movementIDs == payments.map(\.id))
        #expect(found[0].baseTotal == eur("30"))
    }

    @Test func aEuroCardPayingInDollarsCountsInDollars() {
        let payments = [3, 4, 5].map { paid(on: day($0, month: 3), in: "EUR", original: "USD") }

        #expect(candidates(payments).map(\.currency) == ["USD"])
    }

    @Test func paymentsInTheBaseCurrencyAreNotATrip() {
        let home = [3, 4, 5].map { paid(on: day($0, month: 3), in: "EUR") }
        let shownInEuro = [3, 4, 5].map { paid(on: day($0, month: 3), in: "EUR", original: "EUR") }

        #expect(candidates(home + shownInEuro).isEmpty)
    }

    @Test func twoPaymentsAreNotATrip() {
        #expect(candidates(trip([3, 4])).isEmpty)
    }

    @Test func threeDaysWithoutPaymentsEndTheTrip() {
        let first = trip([1, 2, 3])
        let second = trip([7, 8, 9])  // 4 days after the 3rd: three empty days between

        let found = candidates(first + second)

        #expect(found.map(\.movementIDs) == [second.map(\.id), first.map(\.id)])
    }

    @Test func twoDaysApartIsTheSameTrip() {
        #expect(candidates(trip([1, 3, 5])).count == 1)
    }

    @Test func eachCurrencyIsItsOwnTrip() {
        let mixed = trip([3, 4], in: "USD") + trip([5], in: "GBP")

        #expect(candidates(mixed).isEmpty)
        #expect(candidates(trip([3, 4, 5], in: "USD") + trip([3, 4, 5], in: "GBP")).count == 2)
    }

    @Test func aPaymentAlreadyInAnEventIsLeftOut() {
        let inEvent = paid(on: day(4, month: 3), event: UUID())

        #expect(candidates(trip([3, 5]) + [inEvent]).isEmpty)
    }

    @Test(arguments: [
        Event(id: UUID(), name: "New York", startDate: day(4, month: 3), endDate: day(4, month: 3)),
        Event(id: UUID(), name: "In corso", startDate: day(4, month: 3)),
    ])
    func aPaymentInTheDaysOfAnEventIsLeftOut(event: Event) {
        // Proposed in the event's detail instead.
        #expect(candidates(trip([3, 4, 5]), events: [event]).isEmpty)
    }

    @Test(arguments: [
        Event(id: UUID(), name: "Senza date"),
        Event(
            id: UUID(), name: "Archiviato", startDate: day(4, month: 3),
            archivedAt: Date(timeIntervalSince1970: 0)),
    ])
    func anEventWithoutDaysLeavesThePaymentsAlone(event: Event) {
        #expect(candidates(trip([3, 4, 5]), events: [event]).count == 1)
    }

    @Test func incomeTransfersGeneratedAndMergedAreLeftOut() {
        let others = [
            paid(on: day(4, month: 3), kind: .transfer),
            paid(on: day(4, month: 3), origin: .generated),
            paid(on: day(4, month: 3), mergedInto: UUID()),
        ]
        var income = paid(on: day(4, month: 3))
        income.splits = [
            Split(id: UUID(), amount: usd("12"), kind: .income, classifiedBy: .auto)
        ]

        #expect(candidates(trip([3, 5]) + others + [income]).isEmpty)
    }

    // MARK: No

    @Test func noBreaksTheTripForGood() throws {
        let payments = trip([3, 4, 5, 6])
        let proposal = try #require(candidates(payments).first)

        let noes = TripSuggestions.dismissals(of: proposal)

        #expect(noes.count == 3)
        #expect(noes.allSatisfy { $0.kind == .trip })
        #expect(noes.allSatisfy { $0.a.uuidString < $0.b.uuidString })
        #expect(candidates(payments, dismissed: noes.map(\.dismissed)).isEmpty)
    }

    @Test func aNoOfAnotherKindDoesNotBreakTheTrip() {
        let payments = trip([3, 4, 5])
        let merge = Suggestion(.merge, payments[0].id, payments[1].id).dismissed

        #expect(candidates(payments, dismissed: [merge]).count == 1)
    }

    @Test func aNoInTheMiddleSplitsTheTrip() {
        let payments = trip([1, 2, 3, 4, 5, 6])
        let no = Suggestion(.trip, payments[2].id, payments[3].id).dismissed

        let found = candidates(payments, dismissed: [no])

        #expect(found.map(\.movementIDs.count) == [3, 3])
    }

    // MARK: Order and dates

    @Test func theMostRecentTripComesFirst() {
        let march = trip([1, 2, 3], in: "GBP")
        let later = trip([10, 11, 12], in: "USD")

        #expect(candidates(march + later).map(\.currency) == ["USD", "GBP"])
    }

    @Test func aTripThatEndedHasBothDates() throws {
        let proposal = try #require(candidates(trip([15, 16, 17])).first)

        let dates = TripSuggestions.dates(of: proposal, today: today)

        #expect(dates.start == day(15, month: 3))
        #expect(dates.end == day(17, month: 3))
    }

    @Test func aTripWithAPaymentTwoDaysAgoGoesOn() throws {
        let proposal = try #require(candidates(trip([16, 17, 18])).first)

        let dates = TripSuggestions.dates(of: proposal, today: today)

        #expect(dates.start == day(16, month: 3))
        #expect(dates.end == nil)
    }
}
