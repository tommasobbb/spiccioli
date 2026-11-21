import SpiccioliAPI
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
                        ForEach(group.movements) { MovementRow(movement: $0) }
                    }
                }
                if model.canLoadMore {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .task { await model.loadMore() }
                }
            }
            .overlay {
                if model.hasLoaded && model.movements.isEmpty && model.message == nil {
                    ContentUnavailableView(
                        "Nessun movimento", systemImage: "tray",
                        description: Text("Collega una banca dalla scheda Banche."))
                }
            }
            .navigationTitle("Movimenti")
            .refreshable { await model.refresh() }
            .task { await model.load() }
        }
    }
}

private struct MovementRow: View {
    let movement: RemoteMovement

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(movement.title ?? movement.counterparty ?? movement.description)
                    .lineLimit(1)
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
