import SpiccioliCore
import SwiftUI

/// Placeholder screen: proves the app links SpiccioliCore. Replaced by the real features.
struct ContentView: View {
    private let example = try? Money(parsing: "-32.10", currency: "EUR")

    var body: some View {
        ContentUnavailableView {
            Label("Spiccioli", systemImage: "eurosign.circle")
        } description: {
            if let example {
                Text(example.amount, format: .currency(code: example.currency))
                    .monospacedDigit()
            }
        }
    }
}

#Preview {
    ContentView()
}
