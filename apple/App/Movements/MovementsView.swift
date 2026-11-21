import SpiccioliCore
import SwiftUI

struct MovementsView: View {
    @State var model: MovementsModel

    var body: some View {
        NavigationStack {
            List {
                if let message = model.message {
                    Text(message).font(.footnote).foregroundStyle(.orange)
                }
                ForEach(model.days, id: \.day) { group in
                    Section(group.day.startOfDay().formatted(date: .complete, time: .omitted)) {
                        ForEach(group.blocks) { block in
                            NavigationLink(value: block.id) {
                                MovementRow(movement: block.movement)
                            }
                        }
                    }
                }
                if model.pendingEdits > 0 {
                    Text(
                        model.pendingEdits == 1
                            ? "1 modifica da inviare" : "\(model.pendingEdits) modifiche da inviare"
                    )
                    .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .overlay {
                if model.hasLoaded && model.blocks.isEmpty && model.message == nil {
                    ContentUnavailableView(
                        "Nessun movimento", systemImage: "tray",
                        description: Text("Collega una banca dalla scheda Banche."))
                }
            }
            .navigationTitle("Movimenti")
            .navigationDestination(for: UUID.self) { id in
                MovementDetailView(model: model, id: id)
            }
            .refreshable { await model.refresh() }
            .toolbar {
                // The Mac has no pull to refresh.
                Button("Aggiorna", systemImage: "arrow.clockwise") {
                    Task { await model.refresh() }
                }
                .keyboardShortcut("r")
            }
        }
        // On the stack, not on the list: the list counts as gone while a detail is open, and
        // SwiftUI cancels a view's tasks when it goes.
        .task { await model.observe() }
        .task { await model.syncNow() }
    }
}

private struct MovementRow: View {
    let movement: Movement

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(movement.displayTitle)
                    .lineLimit(1)
                    .fontWeight(movement.review == .seen ? .regular : .semibold)
                if movement.status == .pending {
                    Text("In attesa").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(movement.amount.amount, format: .currency(code: movement.amount.currency))
                .monospacedDigit()
                .foregroundStyle(movement.amount.isNegative ? Color.primary : Color.green)
        }
    }
}

extension Movement {
    /// The user's title, else who was paid, else the bank's description.
    var displayTitle: String { title ?? counterparty ?? description }
}
