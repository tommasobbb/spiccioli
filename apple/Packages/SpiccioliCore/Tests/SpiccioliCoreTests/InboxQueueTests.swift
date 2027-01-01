import Foundation
import Testing

@testable import SpiccioliCore

/// A new movement from the bank, paid on this day of November.
private func movement(on dayOfMonth: Int, review: Review = .new) -> MovementBlock {
    let amount = eur("-10.00")
    let date = day(dayOfMonth)
    return MovementBlock(
        movement: Movement(
            id: UUID(), accountID: UUID(), sourceRecordID: UUID(), date: date, bookingDate: date,
            amount: amount, originalAmount: nil, baseAmount: amount, counterparty: "ESSELUNGA",
            description: "POS 1234", title: nil, status: .booked, origin: .source, review: review,
            mergedInto: nil, transferWith: nil, createdAt: Date(timeIntervalSince1970: 0)),
        splits: [
            Split(id: UUID(), amount: amount, kind: nil, classifiedBy: .auto, categoryID: nil)
        ],
        splitsVersion: 1)
}

/// Three movements that wait, newest first, as the Inbox orders them.
private let items = [21, 20, 19].map { InboxItem.movement(movement(on: $0)) }
private let (first, second, third) = (items[0].id, items[1].id, items[2].id)

private func order(_ queue: InboxQueue, of waiting: [InboxItem] = items) -> [UUID] {
    queue.ordered(waiting).map(\.id)
}

@Suite("What comes first in the Inbox")
struct InboxOrderTests {
    @Test func questionsComeBeforeMovements() {
        let question = Suggestion(.transfer, UUID(), UUID())
        let (older, newer) = (movement(on: 3), movement(on: 21))
        let again = movement(on: 1, review: .needsReview)
        let waiting = Inbox.waiting(
            suggestions: [question], in: [older, newer, again, movement(on: 22, review: .seen)])
        #expect(
            waiting == [
                .suggestion(question), .movement(again), .movement(newer), .movement(older),
            ])
    }

    @Test func aNewQueueChangesNothing() {
        #expect(InboxQueue().ordered(items) == items)
        #expect(InboxQueue().ordered([]).isEmpty)
    }
}

@Suite("Reordering the Inbox while it is open")
struct InboxQueueTests {
    private var queue = InboxQueue()

    @Test mutating func laterSendsToTheEnd() {
        queue.keepOnTop(first)
        queue.postpone(first)
        #expect(order(queue) == [second, third, first])
    }

    @Test mutating func postponedOnesKeepTheOrderTheyWerePostponedIn() {
        queue.postpone(first)
        queue.postpone(second)
        #expect(order(queue) == [third, first, second])
        queue.postpone(first)  // again, once everything else was postponed
        #expect(order(queue) == [third, second, first])
    }

    @Test mutating func aRoundOfLaterComesBackToTheFirst() {
        for id in [first, second, third] {
            queue.keepOnTop(id)
            queue.postpone(id)
        }
        #expect(order(queue) == [first, second, third])
    }

    @Test mutating func bringingOneUpLeavesTheOthersInTheirPlace() {
        queue.keepOnTop(first)
        queue.bringUp(third)
        #expect(order(queue) == [third, first, second])
        queue.bringUp(second)
        #expect(order(queue) == [second, first, third])
    }

    @Test mutating func aPostponedOneCanBeBroughtUp() {
        queue.postpone(first)
        queue.bringUp(first)
        #expect(order(queue) == [first, second, third])
    }

    @Test mutating func oneBroughtUpCanBePostponed() {
        queue.bringUp(third)
        queue.postpone(third)
        #expect(order(queue) == [first, second, third])
    }

    @Test mutating func whatArrivesDoesNotTakeThePlaceOfTheOneOnTop() {
        queue.keepOnTop(first)
        let arrived = InboxItem.movement(movement(on: 22))
        #expect(order(queue, of: [arrived] + items) == [first, arrived.id, second, third])
    }

    @Test mutating func whenTheOneOnTopIsSettledTheNextComesUp() {
        queue.bringUp(second)
        #expect(order(queue, of: [items[0], items[2]]) == [first, third])
    }

    /// Confirmed, then "Annulla" while the next one was already on top.
    @Test mutating func whatUndoBringsBackIsOnTopAgain() {
        queue.bringUp(second)
        queue.keepOnTop(first)
        #expect(order(queue) == [second, first, third])
    }
}
