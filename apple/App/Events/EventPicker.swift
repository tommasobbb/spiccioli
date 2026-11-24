import SpiccioliCore
import SwiftUI

/// Pick the event a split belongs to, or none, or make a new one on the spot. Archived events
/// are not offered; one the split already has stays shown, so I can see it and take it off.
struct EventPicker: View {
    let model: EventsModel
    let selected: UUID?
    let onPick: (Event?) -> Void
    @State private var newName = ""
    @Environment(\.dismiss) private var dismiss

    private var offered: [Event] {
        guard let current = model.event(id: selected), current.isArchived else {
            return model.choosable
        }
        return model.choosable + [current]
    }

    var body: some View {
        List {
            if let message = model.message {
                Text(message).font(.footnote).foregroundStyle(.orange)
            }
            row("Nessun evento", subtitle: nil, id: nil) { onPick(nil) }
            ForEach(offered) { event in
                row(event.name, subtitle: event.datesText, id: event.id) { onPick(event) }
            }
            Section("Nuovo evento") {
                TextField("Nome (es. Amsterdam)", text: $newName)
                Button("Crea e scegli", systemImage: "plus") {
                    if let event = model.create(name: newName, startDate: nil, endDate: nil) {
                        onPick(event)
                        dismiss()
                    }
                }
                .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .navigationTitle("Evento")
    }

    private func row(
        _ title: String, subtitle: String?, id: UUID?, pick: @escaping () -> Void
    ) -> some View {
        Button {
            pick()
            dismiss()
        } label: {
            HStack {
                VStack(alignment: .leading) {
                    Text(title).foregroundStyle(Color.primary)
                    if let subtitle {
                        Text(subtitle).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if id == selected { Image(systemName: "checkmark") }
            }
        }
    }
}
