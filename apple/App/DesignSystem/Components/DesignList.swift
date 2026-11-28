import SwiftUI

/// A system List or Form dressed in the design: cool white behind, white rows, hairline
/// separators. Used where the system's drag to reorder and swipe actions matter (Categorie,
/// Regole); elsewhere screens are a ScrollView of `.card()`s.
extension View {
    /// On the List or Form itself.
    func designList() -> some View {
        scrollContentBackground(.hidden)
            .background(Palette.background)
            #if os(iOS)
                .listSectionSpacing(14)
            #endif
    }

    /// On a row (or a ForEach of rows) that sits in a white card.
    func designRow() -> some View {
        listRowBackground(Palette.surface)
            .listRowSeparatorTint(Palette.hairline)
    }

    /// On a row that sits on the background, outside any card: a segmented control, a line of
    /// explanation, a dashed "add" button.
    func bareRow() -> some View {
        listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
    }
}

/// What a screen shows while it has nothing yet: the mascot, what is missing, and the action
/// that adds the first one.
struct EmptyState<Action: View>: View {
    let title: String
    let text: String
    var mood = Spicciolo.Mood.think
    @ViewBuilder var action: () -> Action

    var body: some View {
        VStack(spacing: Spacing.medium) {
            Spicciolo(mood: mood, size: 80)
                .overlay(alignment: .topTrailing) { Doodle.sparkle(size: 18).offset(x: 18, y: -2) }
                .overlay(alignment: .bottomLeading) {
                    Doodle.sparkle(size: 13, fill: Palette.attention).offset(x: -16, y: -8)
                }
            Text(title).typeStyle(.cardTitle).foregroundStyle(Palette.ink)
            Text(text).typeStyle(.caption).multilineTextAlignment(.center)
            action().padding(.top, Spacing.small)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.large)
    }
}

extension EmptyState where Action == EmptyView {
    init(title: String, text: String, mood: Spicciolo.Mood = .think) {
        self.init(title: title, text: text, mood: mood) { EmptyView() }
    }
}
