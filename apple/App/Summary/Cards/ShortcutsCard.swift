import SpiccioliCore
import SwiftUI

/// What waits in the Inbox, and the events: shortcuts to what needs doing, each with its icon
/// (tangerine while something waits in the Inbox, lime once it is all done).
struct ShortcutsCard: View {
    let movements: MovementsModel
    let events: EventsModel
    let showInbox: () -> Void

    private static let grid = [
        GridItem(.flexible(), spacing: Spacing.medium), GridItem(.flexible()),
    ]

    var body: some View {
        let questions = movements.suggestions.count
        let eventCount = events.choosable.count
        return LazyVGrid(columns: Self.grid, spacing: Spacing.medium) {
            Button(action: showInbox) {
                tile(
                    movements.inboxCount, "da classificare",
                    icon: movements.inboxCount > 0
                        ? TileIcon(
                            symbol: "tray.full", fill: Palette.attention, color: Palette.onBright)
                        : TileIcon(pastel: .lime, symbol: "checkmark"),
                    detail: questions == 0
                        ? (movements.inboxCount == 0 ? "Tutto in ordine" : "Nessuna domanda")
                        : questions == 1 ? "1 domanda per te" : "\(questions) domande per te")
            }
            NavigationLink(value: SummaryEvents()) {
                tile(
                    eventCount, eventCount == 1 ? "evento" : "eventi",
                    icon: TileIcon(pastel: .butter, symbol: "airplane"),
                    detail: ongoingEvent.map { "\($0.name) in corso" } ?? "Nessuno in corso")
            }
        }
    }

    /// An event whose days include today (one with no end is still going).
    private var ongoingEvent: Event? {
        let today = CalendarDay(Date())
        return events.choosable.first { event in
            guard let start = event.startDate else { return false }
            return start <= today && today <= (event.endDate ?? today)
        }
    }

    private func tile(
        _ count: Int, _ label: String, icon: TileIcon, detail: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top) {
                Text(count, format: .number)
                    .font(AppFont.display(34, relativeTo: .largeTitle))
                    .tracking(-1)
                    .monospacedDigit()
                Spacer(minLength: 0)
                Image(systemName: icon.symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(icon.color)
                    .frame(width: 34, height: 34)
                    .background(icon.fill, in: .circle)
                    .accessibilityHidden(true)
            }
            Text(label).font(AppFont.text(13.5, weight: .bold, relativeTo: .subheadline))
            Text(detail).typeStyle(.caption).lineLimit(1)
        }
        .card()
    }
}

/// A tile's round icon: its symbol, the circle and the symbol's colour.
private struct TileIcon {
    let symbol: String
    let fill: Color
    let color: Color

    init(symbol: String, fill: Color, color: Color) {
        self.symbol = symbol
        self.fill = fill
        self.color = color
    }

    init(pastel: CategoryPastel, symbol: String) {
        self.init(symbol: symbol, fill: pastel.color, color: Palette.onBright)
    }
}
