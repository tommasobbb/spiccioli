import SpiccioliCore
import SwiftUI

/// A trip I did not make an event for: payments in another currency a few days apart
/// (`TripSuggestions`). "Crea evento" opens the new event's form, "Non era un viaggio" breaks the
/// group for good.
struct TripSuggestionCard: View {
    let trip: TripProposal
    let onCreate: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            HStack(alignment: .top, spacing: Spacing.medium) {
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    Text("Forse un viaggio?").typeStyle(.label).foregroundStyle(Palette.ink)
                    Text("\(trip.movementIDs.count) spese in \(trip.currency) \(trip.daysText)")
                        .typeStyle(.cardTitle)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 4) {
                        Text("In tutto")
                        MoneyText(money: trip.baseTotal)
                    }
                    .typeStyle(.caption)
                }
                Spacer(minLength: 0)
                Doodle.plane(width: 80, trail: Palette.ink).opacity(0.9)
            }
            HStack(spacing: Spacing.small) {
                Button("Non era un viaggio", action: onDismiss).buttonStyle(.ghost(.small))
                Button("Crea evento", action: onCreate).buttonStyle(.confirm(.small))
            }
            .padding(.top, Spacing.small)
        }
        .card()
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
