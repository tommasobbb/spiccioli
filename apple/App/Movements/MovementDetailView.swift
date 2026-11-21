import SpiccioliCore
import SwiftUI

/// One movement: its facts from the bank, and what the user can change on it (title, seen).
struct MovementDetailView: View {
    let model: MovementsModel
    let id: UUID
    @State private var title = ""

    var body: some View {
        if let block = model.block(id: id) {
            details(of: block.movement)
        } else {
            ContentUnavailableView("Movimento non più disponibile", systemImage: "tray")
        }
    }

    @ViewBuilder
    private func details(of movement: Movement) -> some View {
        Form {
            Section {
                LabeledContent("Importo") {
                    Text(movement.amount.amount, format: .currency(code: movement.amount.currency))
                        .monospacedDigit()
                }
                LabeledContent(
                    "Data", value: movement.date.startOfDay().formatted(date: .long, time: .omitted)
                )
                if let counterparty = movement.counterparty {
                    LabeledContent("Controparte", value: counterparty)
                }
                LabeledContent("Descrizione", value: movement.description)
                LabeledContent(
                    "Stato", value: movement.status == .pending ? "In attesa" : "Contabilizzato")
            }
            Section("Titolo") {
                TextField(movement.counterparty ?? movement.description, text: $title)
                    .onSubmit { model.setTitle(title, for: id) }
            }
            Section {
                if movement.review == .seen {
                    Label("Visto", systemImage: "checkmark.circle")
                } else {
                    Button("Segna come visto") { model.markSeen(id) }
                }
            }
        }
        .navigationTitle(movement.displayTitle)
        .onAppear { title = movement.title ?? "" }
        .onDisappear { model.setTitle(title, for: id) }  // going back also saves the title
    }
}
