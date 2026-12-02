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

    /// The day `count` days later (earlier when negative).
    public func adding(days count: Int) -> CalendarDay {
        let date = Self.utc.date(from: DateComponents(year: year, month: month, day: day))!
        return CalendarDay(
            Self.utc.date(byAdding: .day, value: count, to: date)!, calendar: Self.utc)
    }

    /// 1 = Monday ... 7 = Sunday, as in ISO 8601 (Foundation counts from Sunday).
    public var weekday: Int {
        let date = Self.utc.date(from: DateComponents(year: year, month: month, day: day))!
        return (Self.utc.component(.weekday, from: date) + 5) % 7 + 1
    }

    private static let calendar = Calendar(identifier: .gregorian)

    /// Day arithmetic in UTC: no daylight saving, so every day has a midnight and 24 hours.
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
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

    /// `count` months later, or earlier when negative.
    public func adding(months count: Int) -> CalendarMonth {
        let (years, month) = (year * 12 + self.month - 1 + count).quotientAndRemainder(
            dividingBy: 12)
        return CalendarMonth(year: years, month: month + 1)
    }

    /// How many months `self` comes after `other`: negative when before.
    public func months(since other: CalendarMonth) -> Int {
        (year - other.year) * 12 + month - other.month
    }

    /// The first day of the month, also to format it for display ("novembre 2026").
    public var firstDay: CalendarDay {
        try! CalendarDay(year: year, month: month, day: 1)
    }

    /// From the 1st to the last day of the month.
    public var days: ClosedRange<CalendarDay> { firstDay...next.firstDay.adding(days: -1) }

    /// The same days, one by one.
    public var allDays: [CalendarDay] {
        (1...days.upperBound.day).map { firstDay.adding(days: $0 - 1) }
    }

    public static func < (lhs: CalendarMonth, rhs: CalendarMonth) -> Bool {
        (lhs.year, lhs.month) < (rhs.year, rhs.month)
    }
}

/// A week on the calendar, Monday to Sunday (decision log: the weekly ritual counts payment
/// days like the summary counts months).
public struct CalendarWeek: Hashable, Comparable, Sendable {
    public let monday: CalendarDay

    public init(containing day: CalendarDay) {
        monday = day.adding(days: 1 - day.weekday)
    }

    public var sunday: CalendarDay { monday.adding(days: 6) }

    public var days: ClosedRange<CalendarDay> { monday...sunday }

    public var previous: CalendarWeek { CalendarWeek(containing: monday.adding(days: -7)) }

    public var next: CalendarWeek { CalendarWeek(containing: monday.adding(days: 7)) }

    public func contains(_ day: CalendarDay) -> Bool { days.contains(day) }

    public static func < (lhs: CalendarWeek, rhs: CalendarWeek) -> Bool {
        lhs.monday < rhs.monday
    }
}

public enum CalendarDayError: Error, Equatable, Sendable {
    case invalidDay(String)
}
