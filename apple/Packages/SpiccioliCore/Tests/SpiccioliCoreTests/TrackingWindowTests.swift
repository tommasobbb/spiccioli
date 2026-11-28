import Foundation
import Testing

@testable import SpiccioliCore

/// From 1 December 2026.
let december1 = day(1, month: 12)
let fromDecember = TrackingWindow(start: december1)

@Suite("TrackingWindow: the first payment day the app shows")
struct TrackingWindowTests {
    @Test func theStartDayIsTrackedTheDayBeforeIsNot() {
        #expect(fromDecember.isTracked(december1))
        #expect(!fromDecember.isTracked(day(30)))
        #expect(fromDecember.isTracked(day(2, month: 12)))
    }

    @Test func withNoStartEverythingIsTracked() {
        #expect(TrackingWindow.always.isTracked(day(1, month: 1)))
        #expect(TrackingWindow.always.shown([spending([], on: day(1))]).count == 1)
    }

    @Test func aPendingPaymentCountsByItsPaymentDay() {
        let pending = spending(
            [split("-8.00", .expense, in: nil)], on: day(30), status: .pending)

        #expect(fromDecember.shown([pending]).isEmpty)
    }

    @Test func onlyMovementsFromTheStartAreShownInTheirOrder() {
        let late = spending([], on: day(5, month: 12))
        let old = spending([], on: day(20))
        let first = spending([], on: december1)

        #expect(fromDecember.shown([late, old, first]).map(\.id) == [late.id, first.id])
    }

    @Test func theHiddenCountLeavesOutMergedMovements() {
        var merged = spending([], on: day(10))
        merged.movement.mergedInto = UUID()
        let blocks = [spending([], on: day(20)), merged, spending([], on: december1)]

        #expect(fromDecember.hiddenCount(in: blocks) == 1)
        #expect(TrackingWindow.always.hiddenCount(in: blocks) == 0)
    }

    @Test func aSuggestionWithOneTrackedHalfIsShown() {
        let november = spending([split("-30.00", .expense, in: nil)], on: day(28))
        let december = spending([split("30.00", .refund, in: nil)], on: day(3, month: 12))
        let old = spending([], on: day(10))
        let refund = Suggestion(.refund, december.id, november.splits[0].id)
        let merge = Suggestion(.merge, old.id, november.id)

        let shown = fromDecember.shown([refund, merge], in: [november, december, old])

        #expect(shown == [refund])
    }
}
