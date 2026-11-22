import Foundation

/// A day on the calendar, with no time and no time zone (like Python's `datetime.date`).
///
/// Payment date and booking date are calendar days (decision log, 2026-11-21): a `Date` is an
/// instant, so a payment on 31 October at 23:30 could become 1 November in another time zone.
/// In JSON it travels as `"2026-10-31"`.
public struct CalendarDay: Hashable, Comparable, Sendable {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) throws(CalendarDayError) {
        let components = DateComponents(year: year, month: month, day: day)
        guard components.isValidDate(in: Self.calendar) else {
            throw .invalidDay(String(format: "%04d-%02d-%02d", year, month, day))
        }
        self.year = year
        self.month = month
        self.day = day
    }

    /// Parses the ISO format used by the API: `"2026-10-31"`.
    public init(iso: String) throws(CalendarDayError) {
        guard let match = iso.wholeMatch(of: /(\d{4})-(\d{2})-(\d{2})/),
            let year = Int(match.1), let month = Int(match.2), let day = Int(match.3)
        else {
            throw .invalidDay(iso)
        }
        try self.init(year: year, month: month, day: day)
    }

    /// The day an instant falls on in `calendar`'s time zone (today: `CalendarDay(Date())`).
    public init(_ date: Date, calendar: Calendar = .current) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        year = parts.year ?? 1970
        month = parts.month ?? 1
        day = parts.day ?? 1
    }

    /// The day as `"2026-10-31"`.
    public var iso: String { String(format: "%04d-%02d-%02d", year, month, day) }

    /// Midnight of this day in `timeZone`, only to format it for display.
    public func startOfDay(in timeZone: TimeZone = .current) -> Date {
        var calendar = Self.calendar
        calendar.timeZone = timeZone
        return calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    public static func < (lhs: CalendarDay, rhs: CalendarDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    private static let calendar = Calendar(identifier: .gregorian)
}

/// A month on the calendar (November 2026): the period the summary looks at.
public struct CalendarMonth: Hashable, Comparable, Sendable {
    public let year: Int
    /// 1 to 12.
    public let month: Int

    public init(containing day: CalendarDay) {
        self.init(year: day.year, month: day.month)
    }

    private init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    public var previous: CalendarMonth {
        month == 1
            ? CalendarMonth(year: year - 1, month: 12) : CalendarMonth(year: year, month: month - 1)
    }

    public var next: CalendarMonth {
        month == 12
            ? CalendarMonth(year: year + 1, month: 1) : CalendarMonth(year: year, month: month + 1)
    }

    public func contains(_ day: CalendarDay) -> Bool {
        day.year == year && day.month == month
    }

    /// The first day of the month, only to format it for display ("novembre 2026").
    public var firstDay: CalendarDay {
        try! CalendarDay(year: year, month: month, day: 1)
    }

    public static func < (lhs: CalendarMonth, rhs: CalendarMonth) -> Bool {
        (lhs.year, lhs.month) < (rhs.year, rhs.month)
    }
}

public enum CalendarDayError: Error, Equatable, Sendable {
    case invalidDay(String)
}
