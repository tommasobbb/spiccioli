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

    private var canCreate: Bool { !newName.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let message = model.message {
                    Banner(problem: message)
                }
                DividedRows {
                    row("Nessun evento", subtitle: nil, id: nil) { onPick(nil) }
                    ForEach(offered) { event in
                        row(event.name, subtitle: event.datesText, id: event.id) { onPick(event) }
                    }
                }
                .padding(.horizontal, Spacing.regular)
                .card(padding: 0)
                Text("Nuovo evento").typeStyle(.section).padding(.top, Spacing.small)
                VStack(alignment: .leading, spacing: Spacing.medium) {
                    TextField("Nome (es. Amsterdam)", text: $newName)
                        .font(AppFont.text(16, weight: .semibold))
                        .inputField(height: 52)
                    Button("Crea e scegli", action: create)
                        .buttonStyle(.primary(.small))
                        .disabled(!canCreate)
                }
                .card()
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.small)
        }
        .background(Palette.background)
        .screenTitle("Evento")
    }

    private func create() {
        if let event = model.create(name: newName, startDate: nil, endDate: nil) {
            onPick(event)
            dismiss()
        }
    }

    /// An event to pick: an airplane badge, its name and dates, a cobalt ✓ on the one chosen.
    private func row(
        _ title: String, subtitle: String?, id: UUID?, pick: @escaping () -> Void
    ) -> some View {
        Button {
            pick()
            dismiss()
        } label: {
            HStack(spacing: Spacing.medium) {
                ActionRowLabel(
                    title: title, systemImage: id == nil ? "minus" : "airplane", detail: subtitle,
                    tint: id == nil ? nil : .butter)
                if id == selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Palette.accentText)
                }
            }
        }
        .buttonStyle(.plain)
    }
}
