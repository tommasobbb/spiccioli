import Foundation
import SpiccioliCore
import Testing

@Suite("CalendarDay")
struct CalendarDayTests {
    @Test func parsesTheAPIFormat() throws {
        let day = try CalendarDay(iso: "2026-10-31")

        #expect(day == (try CalendarDay(year: 2026, month: 10, day: 31)))
        #expect(day.iso == "2026-10-31")
    }

    @Test(arguments: ["2026-02-30", "2026-13-01", "31/10/2026", "2026-10-31T23:30:00Z", ""])
    func invalidDaysAreRejected(iso: String) {
        #expect(throws: CalendarDayError.invalidDay(iso)) {
            try CalendarDay(iso: iso)
        }
    }

    @Test func ordersByDate() throws {
        let days = try ["2026-11-01", "2025-12-31", "2026-10-31"].map(CalendarDay.init(iso:))

        #expect(days.sorted().map(\.iso) == ["2025-12-31", "2026-10-31", "2026-11-01"])
    }

    @Test func lateEveningStaysOnItsDayInAnyTimeZone() throws {
        let day = try CalendarDay(iso: "2026-10-31")
        let rome = try #require(TimeZone(identifier: "Europe/Rome"))
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))

        for zone in [rome, tokyo] {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            let components = calendar.dateComponents(
                [.year, .month, .day], from: day.startOfDay(in: zone))
            #expect(components.day == 31 && components.month == 10)
        }
    }
}
