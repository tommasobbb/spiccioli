// What this device remembers of the weekly ritual: the weeks I closed, and the weeks I said I did
// not use Satispay. Without it, Home asked to close a week again right after "Settimana chiusa!",
// and the Satispay step came back until a Satispay movement arrived.
// - Kept on the device, not synced: it says what the screen shows, not a fact about money.
// - Only the last weeks are kept: an older week is never the one to close again.

public struct ClosedWeeks: Codable, Hashable, Sendable {
    /// How many weeks are remembered, the most recent ones.
    public static let kept = 8

    /// The Mondays (ISO days) of the weeks closed, and of the weeks without Satispay.
    private var closed: Set<String> = []
    private var withoutSatispay: Set<String> = []

    public init() {}

    public func isClosed(_ week: CalendarWeek) -> Bool {
        closed.contains(week.monday.iso)
    }

    /// "Non l'ho usato": the Satispay step is not asked again for this week.
    public func isWithoutSatispay(_ week: CalendarWeek) -> Bool {
        withoutSatispay.contains(week.monday.iso)
    }

    public mutating func close(_ week: CalendarWeek) {
        closed = Self.recent(closed.union([week.monday.iso]))
    }

    public mutating func markWithoutSatispay(_ week: CalendarWeek) {
        withoutSatispay = Self.recent(withoutSatispay.union([week.monday.iso]))
    }

    /// The `kept` latest Mondays: ISO days sort like the days themselves.
    private static func recent(_ mondays: Set<String>) -> Set<String> {
        Set(mondays.sorted().suffix(kept))
    }
}
