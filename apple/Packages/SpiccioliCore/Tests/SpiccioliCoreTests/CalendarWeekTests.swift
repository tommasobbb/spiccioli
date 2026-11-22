import Foundation
import SpiccioliCore
import Testing

@Suite("CalendarWeek")
struct CalendarWeekTests {
    @Test(arguments: [
        ("2026-11-16", 1), ("2026-11-21", 6), ("2026-11-22", 7), ("2027-01-01", 5),
    ])
    func weekdaysStartOnMonday(iso: String, weekday: Int) throws {
        #expect(try CalendarDay(iso: iso).weekday == weekday)
    }

    @Test func aWeekRunsFromMondayToSunday() throws {
        let week = CalendarWeek(containing: try CalendarDay(iso: "2026-11-19"))

        #expect(week.monday.iso == "2026-11-16")
        #expect(week.sunday.iso == "2026-11-22")
        #expect(week == CalendarWeek(containing: try CalendarDay(iso: "2026-11-22")))
        #expect(week.next == CalendarWeek(containing: try CalendarDay(iso: "2026-11-23")))
    }

    @Test func aWeekCanCrossTheYear() throws {
        let week = CalendarWeek(containing: try CalendarDay(iso: "2027-01-01"))

        #expect(week.monday.iso == "2026-12-28")
        #expect(week.sunday.iso == "2027-01-03")
        #expect(week.contains(try CalendarDay(iso: "2026-12-31")))
        #expect(week.previous.monday.iso == "2026-12-21")
    }

    @Test func addingDaysCrossesMonthsAndLeapDays() throws {
        #expect(try CalendarDay(iso: "2028-02-28").adding(days: 1).iso == "2028-02-29")
        #expect(try CalendarDay(iso: "2026-03-01").adding(days: -1).iso == "2026-02-28")
        // The night the clocks change in Rome still has 24 hours here.
        #expect(try CalendarDay(iso: "2026-10-25").adding(days: 1).iso == "2026-10-26")
    }

    @Test func aMonthRunsToItsLastDay() throws {
        let february = CalendarMonth(containing: try CalendarDay(iso: "2028-02-10"))

        #expect(february.days.lowerBound.iso == "2028-02-01")
        #expect(february.days.upperBound.iso == "2028-02-29")
    }
}
