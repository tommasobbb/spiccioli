import SpiccioliCore
import SwiftUI

/// "Movimenti" and the movements behind a total (a category, cash, an event), the most recent
/// first, in a card or right on a sheet; "Tutti e 23" shows every one. Each row pushes the
/// movement.
struct SummaryLinesSection: View {
    var title = "Movimenti"
    let lines: [SummaryLine]
    let look: (MovementBlock) -> CategoryLook
    let accountName: (Movement) -> String?
    @State private var showingAll = false
    @Environment(\.isOnSheet) private var isOnSheet

    private static let shownFirst = 5

    var body: some View {
        VStack(alignment: .leading, spacing: isOnSheet ? Spacing.tight : 14) {
            header
            card
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).typeStyle(.section)
            Spacer()
            if lines.count > Self.shownFirst {
                Button(showingAll ? "Meno" : "Tutti e \(lines.count)") {
                    withAnimation(.snappy) { showingAll.toggle() }
                }
                .font(AppFont.text(14, weight: .bold, relativeTo: .subheadline))
                .foregroundStyle(Palette.accentText)
            }
        }
        .padding(.top, isOnSheet ? 0 : Spacing.small)
    }

    private var card: some View {
        let shown = showingAll ? lines : Array(lines.prefix(Self.shownFirst))
        return DividedRows {
            ForEach(shown) { line in
                NavigationLink(value: line.block.id) {
                    SummaryLineRow(
                        line: line, look: look(line.block),
                        context: context(of: line.block.movement))
                }
                .buttonStyle(.row)
            }
        }
        .padding(.horizontal, isOnSheet ? 0 : Spacing.regular)
        .padding(.vertical, Spacing.tight)
        .card(padding: 0)
    }

    /// "3 ott · Fineco".
    private func context(of movement: Movement) -> String {
        [
            movement.date.startOfDay().formatted(.dateTime.day().month(.abbreviated)),
            accountName(movement),
        ]
        .compactMap { $0 }
        .joined(separator: " · ")
    }
}
