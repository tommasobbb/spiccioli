import SpiccioliCore
import SwiftUI

/// A trip I did not make an event for: payments in another currency a few days apart
/// (`TripSuggestions`). "Crea evento" opens the new event's form, "No" breaks the group for good.
struct TripSuggestionCard: View {
    let trip: TripProposal
    let onCreate: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Forse un viaggio", systemImage: "airplane").font(.headline)
            Text("Pagamenti in \(trip.currency) \(trip.daysText)")
            HStack(spacing: 4) {
                Text("\(trip.movementIDs.count) pagamenti ·")
                MoneyText(money: trip.baseTotal)
            }
            .font(.subheadline).foregroundStyle(.secondary)
            HStack {
                Button("Crea evento", action: onCreate).buttonStyle(.borderedProminent)
                Button("No", action: onDismiss).buttonStyle(.bordered)
            }
        }
        .padding(.vertical, 2)
    }
}

extension TripProposal {
    /// "dal 3 al 9 marzo", "dal 28 febbraio al 3 marzo".
    var daysText: String {
        let first = firstDay.startOfDay()
        let last = lastDay.startOfDay().formatted(.dateTime.day().month(.wide))
        let sameMonth = (firstDay.year, firstDay.month) == (lastDay.year, lastDay.month)
        let from =
            sameMonth
            ? first.formatted(.dateTime.day()) : first.formatted(.dateTime.day().month(.wide))
        return "dal \(from) al \(last)"
    }
}
