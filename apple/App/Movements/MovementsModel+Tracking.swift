import Foundation
import SpiccioliCore

// "Traccio da…": the movements before the tracking start stay in the store and still count for
// balances and advances; the app only stops showing them (TrackingWindow).
extension MovementsModel {
    /// Follows the tracking start: set here, or on another device and pulled.
    func observeTrackingWindow() async {
        do {
            for try await window in store.trackingWindowUpdates() where window != self.window {
                self.window = window
            }
        } catch is CancellationError {
            return
        } catch {
            message = "Lettura delle preferenze non riuscita."
        }
    }

    /// "1 dicembre 2026", or nil when every movement is shown.
    var trackingStartText: String? {
        window.start.map(Self.longText)
    }

    /// Under the list, while some movements are hidden: why the older ones are not there.
    var hiddenNote: String? {
        guard let start = window.start, window.hiddenCount(in: blocks) > 0 else { return nil }
        return "I movimenti prima del \(Self.longText(start)) non si vedono."
    }

    static func longText(_ day: CalendarDay) -> String {
        day.startOfDay().formatted(.dateTime.day().month(.wide).year())
    }

    /// How many movements a start on `day` would hide (nil: none, every movement shown).
    func hiddenCount(before day: CalendarDay?) -> Int {
        TrackingWindow(start: day).hiddenCount(in: blocks)
    }

    /// Shows only the movements paid from `day` on (nil: all of them), on every device.
    /// True when saved; otherwise `message` says why.
    @discardableResult
    func setTrackingStart(_ day: CalendarDay?) -> Bool {
        guard edit({ try store.setTrackingStart(day) }) else { return false }
        window = TrackingWindow(start: day)  // at once, before the store's update arrives
        return true
    }
}
