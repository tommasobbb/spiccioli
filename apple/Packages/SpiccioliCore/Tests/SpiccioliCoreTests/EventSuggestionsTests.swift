import Foundation
import Testing

@testable import SpiccioliCore

@Suite("EventSuggestions: expenses paid in an event's days")
struct EventSuggestionsTests {
    let amsterdam = Event(
        id: UUID(), name: "Amsterdam", startDate: day(1, month: 10), endDate: day(4, month: 10))
    let restaurants = category(nil, key: "restaurants", position: 0)
    let today = day(20, month: 10)

    var tree: CategoryTree { CategoryTree([restaurants]) }

    func expense(_ amount: String = "-30", event: UUID? = nil) -> Split {
        Split(
            id: UUID(), amount: eur(amount), kind: .expense, classifiedBy: .auto,
            categoryID: restaurants.id, eventID: event)
    }

    func paid(_ splits: [Split], on date: CalendarDay = day(2, month: 10)) -> MovementBlock {
        spending(splits, on: date)
    }

    func candidates(
        _ blocks: [MovementBlock], for event: Event? = nil, dismissed: [DismissedSuggestion] = []
    ) -> [Suggestion] {
        EventSuggestions.candidates(
            for: event ?? amsterdam, in: blocks, dismissed: dismissed, today: today)
    }

    // MARK: Which days

    @Test func theDaysOfTheEventCountWithBothEnds() {
        let before = paid([expense()], on: day(30, month: 9))
        let first = paid([expense()], on: day(1, month: 10))
        let last = paid([expense()], on: day(4, month: 10))
        let after = paid([expense()], on: day(5, month: 10))

        let found = candidates([before, first, last, after])

        #expect(found == [last, first].map { Suggestion(.event, $0.id, amsterdam.id) })
    }

    @Test func anEventWithOnlyAStartGoesOnUntilToday() {
        let going = Event(id: UUID(), name: "Cucina", startDate: day(10, month: 10))
        let inside = paid([expense()], on: today)
        let tomorrow = paid([expense()], on: today.adding(days: 1))

        let found = candidates([inside, tomorrow], for: going)

        #expect(found == [Suggestion(.event, inside.id, going.id)])
    }

    @Test(arguments: [
        Event(id: UUID(), name: "Senza date"),
        Event(id: UUID(), name: "Solo fine", endDate: day(4, month: 10)),
        Event(
            id: UUID(), name: "Archiviato", startDate: day(1, month: 10),
            endDate: day(4, month: 10), archivedAt: Date(timeIntervalSince1970: 0)),
    ])
    func someEventsProposeNothing(_ event: Event) {
        #expect(candidates([paid([expense()])], for: event).isEmpty)
    }

    // MARK: Which movements

    @Test func onlyMoneySpentOnAnExpenseIsProposed() {
        let income = paid([
            Split(id: UUID(), amount: eur("50"), kind: .income, classifiedBy: .user)
        ])
        let refund = paid([
            Split(id: UUID(), amount: eur("20"), kind: .refund, classifiedBy: .user)
        ])
        let withdrawal = paid([
            Split(
                id: UUID(), amount: eur("-100"), kind: .transfer, classifiedBy: .user,
                transferAccountID: UUID())
        ])
        let notClassified = paid([
            Split(id: UUID(), amount: eur("-9"), kind: nil, classifiedBy: .auto)
        ])

        #expect(candidates([income, refund, withdrawal, notClassified]).isEmpty)
    }

    @Test func aMovementAlreadyInAnEventIsNotProposed() {
        let here = paid([expense(event: amsterdam.id)])
        let elsewhere = paid([expense(event: UUID())])

        #expect(candidates([here, elsewhere]).isEmpty)
    }

    @Test func anExpensePartlyInAnotherEventIsProposedForItsFreePart() throws {
        let free = expense("-20")
        let paris = expense("-10", event: UUID())
        let dinner = paid([free, paris])

        let found = try #require(candidates([dinner]).first)
        let mutation = EventSuggestions.accept(
            found, in: [dinner], categories: tree, newID: UUID.init)

        guard case .replaceSplits(_, _, _, let splits) = mutation else {
            Issue.record("expected replaceSplits")
            return
        }
        #expect(splits.map(\.eventID) == [amsterdam.id, paris.eventID])
    }

    @Test func aNoRemovesTheSuggestion() {
        let dinner = paid([expense()])
        let no = Suggestion(.event, dinner.id, amsterdam.id).dismissed

        #expect(candidates([dinner], dismissed: [no]).isEmpty)
        #expect(no.kind == .event)
    }

    @Test func generatedAndMergedMovementsAreNotProposed() {
        var merged = paid([expense()])
        merged.movement.mergedInto = UUID()
        let half = paid([expense()])
        let generated = MovementBlock(
            movement: Movement(
                id: half.id, accountID: half.movement.accountID, sourceRecordID: nil,
                date: half.movement.date, bookingDate: half.movement.date,
                amount: half.movement.amount, originalAmount: nil,
                baseAmount: half.movement.baseAmount, counterparty: nil, description: "",
                title: nil, status: .booked, origin: .generated, review: .seen, mergedInto: nil,
                transferWith: nil, createdAt: Date(timeIntervalSince1970: 0)),
            splits: half.splits, splitsVersion: 1)

        #expect(candidates([merged, generated]).isEmpty)
    }

    // MARK: Yes

    @Test func aYesPutsTheEventOnTheFreeExpenseSplitsAndMakesThemMine() {
        let dinner = expense("-80")
        let tip = Split(id: UUID(), amount: eur("-5"), kind: .expense, classifiedBy: .user)
        let transfer = Split(
            id: UUID(), amount: eur("-15"), kind: .transfer, classifiedBy: .auto,
            transferAccountID: UUID())
        let block = paid([dinner, tip, transfer])
        let suggestion = Suggestion(.event, block.id, amsterdam.id)

        let mutation = EventSuggestions.accept(
            suggestion, in: [block], categories: tree, newID: UUID.init)

        guard case .replaceSplits(_, let movementID, let base, let splits) = mutation else {
            Issue.record("expected replaceSplits")
            return
        }
        #expect(movementID == block.id)
        #expect(base == block.splitsVersion)
        #expect(splits.map(\.eventID) == [amsterdam.id, amsterdam.id, nil])
        #expect(splits.map(\.classifiedBy) == [.user, .user, .auto])
    }

    @Test func aYesForAMovementThatIsGoneDoesNothing() {
        let suggestion = Suggestion(.event, UUID(), amsterdam.id)

        #expect(
            EventSuggestions.accept(suggestion, in: [], categories: tree, newID: UUID.init) == nil)
    }

    @Test func theGeneralAcceptLeavesEventsToEventSuggestions() {
        let block = paid([expense()])
        let suggestion = Suggestion(.event, block.id, amsterdam.id)

        #expect(Suggestions.accept(suggestion, in: [block], newID: UUID.init) == nil)
    }
}
