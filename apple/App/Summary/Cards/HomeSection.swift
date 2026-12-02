import SwiftUI

/// A card of the Home with its title above, as "Dove sono andati".
struct HomeSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).typeStyle(.section).padding(.top, 10)
            content
        }
    }
}

/// What a card over several months says while there is one month only.
struct OneMonthOnly: View {
    var body: some View {
        Text("Il confronto parte dal secondo mese.")
            .typeStyle(.caption)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
