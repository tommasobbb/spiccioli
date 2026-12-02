import SpiccioliCore
import SwiftUI

/// Traccio da…: the first payment day the app shows, on every device. The movements paid
/// before it stay in the store and still count for the balances: they are only hidden from the
/// lists, the Inbox, the summary, events, the ritual and the suggestions.
struct TrackingStartView: View {
    let model: MovementsModel
    @State private var day: Date
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    init(model: MovementsModel) {
        self.model = model
        // What is set now, or the 1st of this month: the usual answer ("from December").
        let today = CalendarDay(Date())
        let start = model.window.start ?? CalendarMonth(containing: today).firstDay
        _day = State(initialValue: start.startOfDay())
    }

    private var chosen: CalendarDay { CalendarDay(day) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(
                    "I movimenti pagati prima di questo giorno spariscono da Inbox, Movimenti, "
                        + "Home, eventi e proposte, anche sugli altri dispositivi."
                )
                .typeStyle(.body)
                .padding(.horizontal, Spacing.tight)
                if let message = model.message {
                    Banner(problem: message)
                }
                calendarCard
                Text(sentence)
                    .typeStyle(.caption)
                    .padding(.horizontal, Spacing.tight)
                Button("Salva") {
                    save(chosen)
                }
                .buttonStyle(.primary(.regular, fullWidth: true))
                .keyboardShortcut(.defaultAction)
                .padding(.top, Spacing.small)
                if model.window.start != nil {
                    Button("Da sempre") {
                        save(nil)
                    }
                    .buttonStyle(.ghost(.regular, fullWidth: true))
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.small)
        }
        .background(Palette.background)
        .screenTitle("Traccio da")
    }

    private var calendarCard: some View {
        // `in: ...last` is a range open on the left (Python: no lower bound, up to `last`).
        DatePicker(
            "Traccio da", selection: $day, in: ...Self.lastChoice, displayedComponents: .date
        )
        .datePickerStyle(.graphical)
        .labelsHidden()
        .tint(Palette.accentCalendar)
        .card()
    }

    /// Up to the 1st of next month: on 28 November I can already start from 1 December. Later
    /// than that would only hide everything for weeks.
    private static var lastChoice: Date {
        CalendarMonth(containing: CalendarDay(Date())).next.firstDay.startOfDay()
    }

    /// "12 movimenti prima di questa data non si vedono. I saldi dei conti non cambiano."
    /// A start after today adds that until then nothing shows.
    private var sentence: String {
        let hidden = model.hiddenCount(before: chosen)
        let movements =
            switch hidden {
            case 0: "Nessun movimento prima di questa data."
            case 1: "1 movimento prima di questa data non si vede."
            default: "\(hidden) movimenti prima di questa data non si vedono."
            }
        let untilThen =
            chosen > CalendarDay(Date()) ? " Fino ad allora non vedrai nessun movimento." : ""
        return "\(movements)\(untilThen) I saldi dei conti non cambiano."
    }

    private func save(_ start: CalendarDay?) {
        guard model.setTrackingStart(start) else { return }
        toasts.show(
            start.map { "Traccio dal \(MovementsModel.longText($0))" } ?? "Traccio da sempre")
        dismiss()
    }
}
