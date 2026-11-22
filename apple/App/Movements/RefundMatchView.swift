import SpiccioliCore
import SwiftUI

/// The refund being matched: which split of which movement. Identifiable for `.sheet(item:)`.
struct RefundMatch: Identifiable {
    let movementID: UUID
    let splitID: UUID

    var id: UUID { splitID }
}

/// "È un rimborso? Di cosa?": choose the expenses money that came in pays back. Open advances
/// come first, then recent expenses; the amounts are proposed in proportion to what each still
/// misses, then I can change them. Saving makes the split a refund with those allocations.
struct RefundMatchView: View {
    let model: MovementsModel
    let block: MovementBlock
    let split: Split
    /// The expenses chosen, in the order I chose them.
    @State private var chosen: [UUID] = []
    /// The amount typed (or proposed) for each chosen expense, without sign.
    @State private var amounts: [UUID: String] = [:]
    /// Who sent it; proposed from the counterparty until I choose.
    @State private var sender: UUID?
    @State private var senderChosen = false
    @State private var newSender = ""
    @Environment(\.dismiss) private var dismiss

    init(model: MovementsModel, block: MovementBlock, split: Split) {
        self.model = model
        self.block = block
        self.split = split
        _chosen = State(initialValue: split.allocations.map(\.expenseSplitID))
        _amounts = State(
            initialValue: Dictionary(
                uniqueKeysWithValues: split.allocations.map {
                    ($0.expenseSplitID, PieceDraft.text(of: $0.amount))
                }))
        _sender = State(initialValue: split.personID)
        _senderChosen = State(initialValue: split.personID != nil)
    }

    private var refund: Money { model.refundAmount(of: split, in: block) }

    /// The allocations as typed; nil while an amount is not a number.
    private var allocations: [RefundAllocation]? {
        var allocations: [RefundAllocation] = []
        for id in chosen {
            guard let value = AccountsModel.parseAmount(amounts[id] ?? ""),
                let amount = try? Money(value, currency: refund.currency)
            else { return nil }
            allocations.append(RefundAllocation(expenseSplitID: id, amount: amount))
        }
        return allocations
    }

    var body: some View {
        let candidates = model.refundCandidates(for: block, splitID: split.id)
        let open = candidates.filter(\.isOpen)
        let recent = candidates.filter { !$0.isOpen }
        let matched = allocations?.reduce(Decimal.zero) { $0 + $1.amount.amount }
        Form {
            if let message = model.message {
                Text(message).font(.footnote).foregroundStyle(.orange)
            }
            Section {
                LabeledContent("Rimborso") { MoneyText(money: refund) }
                LabeledContent("Non abbinato") {
                    if let matched {
                        let rest = try! Money(refund.amount - matched, currency: refund.currency)
                        MoneyText(money: rest).foregroundStyle(rest.amount < 0 ? .red : .primary)
                    } else {
                        Text("Importo non valido").foregroundStyle(.orange)
                    }
                }
            } footer: {
                Text(
                    "La parte abbinata abbassa la spesa nel suo mese e nella sua categoria; "
                        + "quella non abbinata conta come un reso nel mese di oggi.")
            }
            senderSection
            if !open.isEmpty {
                Section("Anticipi aperti") {
                    ForEach(open) { row($0) }
                }
            }
            Section("Spese recenti") {
                if recent.isEmpty {
                    Text("Nessuna spesa negli ultimi tre mesi.").foregroundStyle(.secondary)
                }
                ForEach(recent) { row($0) }
            }
        }
        .navigationTitle("Di cosa è il rimborso?")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Salva") {
                    if let allocations,
                        model.matchRefund(split.id, of: block.id, to: allocations, from: sender)
                    {
                        dismiss()
                    }
                }
                .disabled(allocations == nil || chosen.isEmpty)
            }
        }
    }

    /// "Da chi?": the people owing me on the chosen expenses first, a new name, or nobody.
    private var senderSection: some View {
        Section {
            Picker(
                "Da chi?",
                selection: Binding(
                    get: { sender },
                    set: {
                        sender = $0
                        senderChosen = true
                    })
            ) {
                Text("Non lo dico").tag(UUID?.none)
                ForEach(model.possibleSenders(for: chosen)) { person in
                    Text(person.name).tag(Optional(person.id))
                }
            }
            HStack {
                TextField("Un altro nome", text: $newSender).onSubmit(addSender)
                if !newSender.trimmingCharacters(in: .whitespaces).isEmpty {
                    Button("Aggiungi", action: addSender)
                }
            }
        } footer: {
            Text("Conta per la sua parte nelle spese che ha restituito.")
        }
    }

    private func addSender() {
        guard let person = model.addPerson(named: newSender) else { return }
        sender = person.id
        senderChosen = true
        newSender = ""
    }

    @ViewBuilder
    private func row(_ candidate: RefundCandidate) -> some View {
        let isChosen = chosen.contains(candidate.id)
        Button {
            toggle(candidate.id)
        } label: {
            HStack {
                Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isChosen ? Color.accentColor : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(candidate.movement.displayTitle).foregroundStyle(.primary)
                    Text(detail(of: candidate)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                MoneyText(money: candidate.split.amount).foregroundStyle(.primary)
            }
        }
        if isChosen {
            TextField(
                "Quanto paga indietro",
                text: Binding(
                    get: { amounts[candidate.id] ?? "" }, set: { amounts[candidate.id] = $0 })
            )
            #if os(iOS)
                .keyboardType(.decimalPad)
            #endif
        }
    }

    /// "30 ott · aspetto 75,00 €, tornati 0,00 €".
    private func detail(of candidate: RefundCandidate) -> String {
        var parts = [
            candidate.movement.date.startOfDay().formatted(date: .abbreviated, time: .omitted)
        ]
        if let status = candidate.status {
            if let expected = status.expected {
                parts.append(
                    "aspetto " + expected.amount.formatted(.currency(code: expected.currency)))
            } else if candidate.isOpen {
                parts.append("non so quanto")
            }
            parts.append(
                "tornati "
                    + status.refunded.amount.formatted(.currency(code: status.refunded.currency)))
        }
        return parts.joined(separator: " · ")
    }

    /// Choosing or leaving an expense proposes the amounts again for all of them.
    private func toggle(_ id: UUID) {
        if let index = chosen.firstIndex(of: id) {
            chosen.remove(at: index)
        } else {
            chosen.append(id)
        }
        let proposed = model.proposedAllocations(for: split, in: block, to: chosen)
        amounts = Dictionary(
            uniqueKeysWithValues: proposed.map {
                ($0.expenseSplitID, PieceDraft.text(of: $0.amount))
            })
        if !senderChosen {
            sender = model.proposedSender(of: block, for: chosen)
        }
    }
}
