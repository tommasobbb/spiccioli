import Foundation
import Testing

@testable import SpiccioliCore

@Suite("Events: what a trip cost me")
struct EventsTests {
    let amsterdam = Event(id: UUID(), name: "Amsterdam", startDate: day(1, month: 10))
    let restaurants = category(nil, key: "restaurants", position: 0)
    let travel = category(nil, key: "travel", position: 1)

    var tree: CategoryTree { CategoryTree([restaurants, travel]) }

    func summary(_ blocks: [MovementBlock]) -> EventSummary {
        Events.summary(of: amsterdam, blocks: blocks, categories: tree, baseCurrency: "EUR")
    }

    func expense(
        _ amount: String, _ advance: Advance.Mode? = nil, in category: Category? = nil,
        event: Bool = true
    ) -> Split {
        Split(
            id: UUID(), amount: eur(amount), kind: .expense, classifiedBy: .user,
            categoryID: category?.id, advance: advance.map { Advance(mode: $0) },
            eventID: event ? amsterdam.id : nil)
    }

    func refund(_ amount: String, for allocations: [(Split, String)] = [], event: Bool) -> Split {
        Split(
            id: UUID(), amount: eur(amount), kind: .refund, classifiedBy: .user,
            allocations: allocations.map {
                RefundAllocation(expenseSplitID: $0.0.id, amount: eur($0.1))
            },
            eventID: event ? amsterdam.id : nil)
    }

    @Test func aDinnerFor4CountsMyQuarter() {
        let dinner = expense("-100", .equalSplit(parts: 4), in: restaurants)

        let result = summary([spending([dinner], on: day(2, month: 10))])

        #expect(result.total == eur("25"))
        #expect(result.expenses.map(\.categoryID) == [restaurants.id])
        #expect(result.lines.map(\.amount) == [eur("25")])
        #expect(result.lines.map(\.paid) == [eur("100")])
    }

    @Test func onlyTheSplitsInTheEventCount() {
        let dinner = expense("-100", in: restaurants)
        let groceries = expense("-30", in: restaurants, event: false)

        let result = summary([spending([dinner, groceries])])

        #expect(result.total == eur("100"))
        #expect(result.lines.count == 1)
    }

    @Test func theDatesOfTheEventAreNotAFilter() {
        let late = expense("-40", in: travel)

        let result = summary([spending([late], on: day(20, month: 12))])

        #expect(result.total == eur("40"))
    }

    @Test func aMatchedRefundOutsideTheEventLowersIt() {
        let dinner = expense("-100", .unknown, in: restaurants)
        let back = refund("60", for: [(dinner, "60")], event: false)

        let result = summary([spending([dinner], on: day(2, month: 10)), spending([back])])

        #expect(result.total == eur("40"))
        #expect(result.isProvisional)
    }

    @Test func anUnmatchedRefundInTheEventLowersIt() {
        let ticket = expense("-200", in: travel)
        let back = refund("50", event: true)

        let result = summary([spending([ticket]), spending([back])])

        #expect(result.total == eur("150"))
    }

    @Test func anExpenseOnCashIDontFollowCounts() {
        let cash = UUID()
        let fries = expense("-6", in: restaurants)

        let result = summary([spending([fries], account: cash)])

        #expect(result.total == eur("6"))
    }

    @Test func aMergedMovementDoesNotCountTwice() {
        var merged = spending([expense("-10")])
        merged.movement.mergedInto = UUID()

        #expect(summary([merged]).total == eur("0"))
    }

    @Test func aTransferLosesTheEventWhenIEditIt() throws {
        let block = spending([expense("-200")])
        var piece = block.splits[0]
        piece.kind = .transfer
        piece.transferAccountID = UUID()

        let edited = try block.edited([piece], categories: tree)

        #expect(edited[0].eventID == nil)
    }

    @Test func addingOnlyTheEventMakesTheSplitMine() throws {
        let automatic = Split(
            id: UUID(), amount: eur("-30"), kind: .expense, classifiedBy: .auto,
            categoryID: restaurants.id)
        let block = spending([automatic])
        var piece = automatic
        piece.eventID = amsterdam.id

        let edited = try block.edited([piece], categories: tree)

        #expect(edited[0].eventID == amsterdam.id)
        #expect(edited[0].classifiedBy == .user)
    }

    @Test func theListPutsRecentTripsFirstAndArchivedOnesLast() {
        let old = Event(id: UUID(), name: "Parigi", startDate: day(1, month: 3))
        let kitchen = Event(id: UUID(), name: "Cucina")
        let gone = Event(
            id: UUID(), name: "Roma", startDate: day(1, month: 11),
            archivedAt: Date(timeIntervalSince1970: 0))

        let list = Events.sorted([kitchen, gone, old, amsterdam])

        #expect(list.map(\.name) == ["Amsterdam", "Parigi", "Cucina", "Roma"])
        #expect(Events.choosable([gone, kitchen]).map(\.name) == ["Cucina"])
    }
}
