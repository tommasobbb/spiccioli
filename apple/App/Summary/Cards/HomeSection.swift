import SwiftUI

/// A card of the Home with its title above, as "Dove sono andati": a stretch of the sheet, with no
/// card around it.
struct HomeSection<Content: View>: View {
    let title: String
    /// "Tutte" / "Meno" after the title; nil when everything is already there.
    var showingAll: Binding<Bool>?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).typeStyle(.section)
                Spacer(minLength: Spacing.small)
                if let showingAll {
                    Button(showingAll.wrappedValue ? "Meno" : "Tutte") {
                        withAnimation(.snappy) { showingAll.wrappedValue.toggle() }
                    }
                    .font(AppFont.text(14, weight: .bold, relativeTo: .subheadline))
                    .foregroundStyle(Palette.accentText)
                }
            }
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
