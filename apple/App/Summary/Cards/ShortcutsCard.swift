import SpiccioliCore
import SwiftUI

/// What waits in the Inbox, and the events: two rows that open them. The Inbox has the coin with
/// how many things wait there, or a lime tick once it is all done.
struct ShortcutsCard: View {
    let movements: MovementsModel
    let events: EventsModel
    let showInbox: () -> Void

    var body: some View {
        let waiting = movements.inboxCount
        DividedRows {
            Button(action: showInbox) {
                ActionRowLabel(
                    title: waiting > 0 ? "Da classificare" : "Inbox in ordine",
                    systemImage: "checkmark", detail: inboxDetail, tint: .lime, waiting: waiting,
                    opensPage: true)
            }
            NavigationLink(value: SummaryEvents()) {
                ActionRowLabel(
                    title: "Eventi", systemImage: "airplane", detail: eventsDetail, tint: .butter,
                    opensPage: true)
            }
        }
        .buttonStyle(.row)
    }

    private var inboxDetail: String {
        guard movements.inboxCount > 0 else { return "Niente da classificare" }
        return switch movements.suggestions.count {
        case 0: "Nessuna domanda"
        case 1: "1 domanda per te"
        case let count: "\(count) domande per te"
        }
    }

    private var eventsDetail: String {
        if let ongoingEvent { return "\(ongoingEvent.name) in corso" }
        return switch events.choosable.count {
        case 0: "Viaggi e progetti"
        case 1: "1 evento, non in corso"
        case let count: "\(count) eventi, nessuno in corso"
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
}
