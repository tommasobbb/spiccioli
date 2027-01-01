#if DEBUG
    import SpiccioliCore
    import SwiftUI

    /// A screen on two floors with invented data, to try its bar, its scroll, the page that opens
    /// from a row and the digits that roll (Debug builds only, from the design gallery).
    struct FloorGallery: View {
        @Environment(\.dismiss) private var dismiss
        @State private var isPreviousMonth = false

        private static let rows = [
            FloorRow(look: CategoryLook(.cobalt, "house"), title: "Casa", amount: "650.00"),
            FloorRow(look: CategoryLook(.lime, "cart"), title: "Spesa", amount: "175.95"),
            FloorRow(look: CategoryLook(.mint, "bolt"), title: "Bollette", amount: "109.19"),
            FloorRow(
                look: CategoryLook(.peach, "fork.knife"), title: "Ristoranti e bar",
                amount: "107.00"),
            FloorRow(look: CategoryLook(.lilac, "figure.run"), title: "Sport", amount: "39.90"),
            FloorRow(look: CategoryLook(.rose, "bag"), title: "Shopping", amount: "37.40"),
            FloorRow(look: CategoryLook(.butter, "tram"), title: "Trasporti", amount: "22.40"),
            FloorRow(look: .unclassified, title: "Da classificare", amount: "9.00"),
        ]

        nonisolated static func eur(_ amount: String) -> Money {
            try! Money(parsing: amount, currency: "EUR")
        }

        private var total: Money {
            Self.eur(isPreviousMonth ? "1342.10" : "1179.43")
        }

        var body: some View {
            NavigationStack {
                FloorScreen(
                    title: isPreviousMonth ? "Novembre" : "Dicembre", floor: .month, waiting: 3,
                    summary: total.shown()
                ) {
                    VStack(alignment: .leading, spacing: Spacing.small) {
                        Text("Speso finora · giorno 22 di 31").typeFont(.caption)
                            .foregroundStyle(.secondary)
                        HeroAmount(money: total)
                        Pill(title: "15,00 € meno che al 22 novembre")
                    }
                } sheet: {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Dove sono andati").typeStyle(.section)
                            .padding(.bottom, Spacing.small)
                        ForEach(Self.rows + Self.rows.map(\.again)) { row in
                            NavigationLink(value: row) { label(row) }
                                .buttonStyle(.row)
                                .zoomSource(row)
                        }
                    }
                } actions: {
                    ToolbarItemGroup {
                        Button("Mese prima", systemImage: "chevron.left") {
                            withAnimation(.snappy) { isPreviousMonth = true }
                        }
                        .disabled(isPreviousMonth)
                        Button("Mese dopo", systemImage: "chevron.right") {
                            withAnimation(.snappy) { isPreviousMonth = false }
                        }
                        .disabled(!isPreviousMonth)
                        Button("Chiudi", systemImage: "xmark") { dismiss() }
                    }
                }
                .navigationDestination(for: FloorRow.self) { row in
                    page(row).zoomDestination(row)
                }
            }
            .zoomStack()
        }

        private func label(_ row: FloorRow) -> some View {
            HStack(spacing: Spacing.medium) {
                CategoryBadge(look: row.look)
                Text(row.title).typeStyle(.strong)
                Spacer()
                MoneyText(money: row.money).typeStyle(.strong)
            }
            .padding(.vertical, Spacing.small)
        }

        private func page(_ row: FloorRow) -> some View {
            FloorScreen(
                title: row.title, floor: .category(row.look), summary: row.money.shown()
            ) {
                VStack(alignment: .leading, spacing: Spacing.small) {
                    Text("Dicembre").typeFont(.caption).foregroundStyle(.secondary)
                    HeroAmount(money: row.money)
                    Text("Di solito 40,00 €").typeFont(.body)
                }
            } sheet: {
                Text("Movimenti").typeStyle(.section)
            }
        }
    }

    private struct FloorRow: Hashable, Identifiable {
        let look: CategoryLook
        let title: String
        let amount: String
        var copy = 1
        var id: String { "\(title) \(copy)" }
        var money: Money { FloorGallery.eur(amount) }

        /// The same row a second time, so the page is long enough to scroll.
        var again: FloorRow {
            FloorRow(look: look, title: title, amount: amount, copy: 2)
        }
    }
#endif
