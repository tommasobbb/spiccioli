import Foundation
import Testing

@testable import SpiccioliCore

@Suite("The weeks this device remembers")
struct ClosedWeeksTests {
    /// The week of November 2026 holding `day`.
    func week(_ day: Int) -> CalendarWeek {
        CalendarWeek(containing: try! CalendarDay(iso: String(format: "2026-11-%02d", day)))
    }

    @Test func aClosedWeekStaysClosedAndTheNextOneIsOpen() {
        var weeks = ClosedWeeks()
        weeks.close(week(18))

        #expect(weeks.isClosed(week(22)))
        #expect(!weeks.isClosed(week(25)))
        #expect(!weeks.isWithoutSatispay(week(18)))
    }

    @Test func withoutSatispayIsRememberedOnItsOwn() {
        var weeks = ClosedWeeks()
        weeks.markWithoutSatispay(week(18))

        #expect(weeks.isWithoutSatispay(week(16)))
        #expect(!weeks.isClosed(week(18)))
    }

    @Test func onlyTheLatestWeeksAreKept() {
        var weeks = ClosedWeeks()
        let mondays = (0..<10).map { CalendarWeek(containing: week(2).monday.adding(days: 7 * $0)) }
        for monday in mondays { weeks.close(monday) }

        #expect(!weeks.isClosed(mondays[1]))
        #expect(weeks.isClosed(mondays[2]))
        #expect(weeks.isClosed(mondays[9]))
    }

    @Test func itSurvivesBeingSavedAndRead() throws {
        var weeks = ClosedWeeks()
        weeks.close(week(18))
        weeks.markWithoutSatispay(week(25))

        let read = try JSONDecoder().decode(ClosedWeeks.self, from: JSONEncoder().encode(weeks))
        #expect(read == weeks)
    }
}
