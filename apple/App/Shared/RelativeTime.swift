import Foundation
import SpiccioliCore

/// How long ago, the way the mockups say it: "adesso", "10 min fa", "3 ore fa", "ieri",
/// "12 giorni fa". The system's relative formatter rounds 12 days to "settimana scorsa", which
/// hides how stale a count is.
enum RelativeTime {
    static func ago(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return "adesso" }
        if seconds < 3600 { return "\(Int(seconds / 60)) min fa" }
        let days =
            calendar.dateComponents(
                [.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)
            ).day ?? 0
        if days < 1 {
            let hours = Int(seconds / 3600)
            return hours == 1 ? "1 ora fa" : "\(hours) ore fa"
        }
        return days == 1 ? "ieri" : "\(days) giorni fa"
    }

    /// "domenica 16 nov".
    static func day(_ day: CalendarDay) -> String {
        day.startOfDay().formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
    }
}
