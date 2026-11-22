import SpiccioliCore
import SwiftUI

/// "Chi mi deve", inside "Per altri": each person who owes me on this expense, their share (in
/// grey when it is an equal one) and what they gave back; adding someone, by a name I already
/// used or a new one. The numbers come from the Core (`Advances.debtorStatus`).
struct DebtorRows: View {
    let model: MovementsModel
    let block: MovementBlock
    let split: Split
    @State private var newName = ""
    @State private var editing: Person?
    @State private var share = ""

    private var currency: String { block.movement.baseAmount.currency }

    var body: some View {
        let statuses = model.debtorStatus(of: split, in: block)
        ForEach(statuses, id: \.personID) { status in
            row(status)
                .swipeActions {
                    Button("Togli", systemImage: "person.badge.minus", role: .destructive) {
                        model.removeDebtor(status.personID, on: split.id, of: block.id)
                    }
                }
                .contextMenu {
                    if split.advance?.mode != .unknown, let person = model.person(status.personID) {
                        Button("Scrivi la parte", systemImage: "pencil") { startEditing(person) }
                    }
                    if status.isShareWritten {
                        Button("Parte uguale agli altri", systemImage: "equal") {
                            model.setDebtorShare(
                                nil, for: status.personID, on: split.id, of: block.id)
                        }
                    }
                    Button("Togli", systemImage: "person.badge.minus", role: .destructive) {
                        model.removeDebtor(status.personID, on: split.id, of: block.id)
                    }
                }
        }
        TextField("Aggiungi chi mi deve", text: $newName)
            .onSubmit(addNew)
            .alert(
                "La parte di \(editing?.name ?? "")",
                isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })
            ) {
                TextField("Importo (es. 25)", text: $share)
                    #if os(iOS)
                        .keyboardType(.decimalPad)
                    #endif
                Button("Salva", action: saveShare)
                Button("Annulla", role: .cancel) { editing = nil }
            }
        ForEach(suggested(listed: Set(statuses.map(\.personID)))) { person in
            Button("Aggiungi \(person.name)", systemImage: "person.badge.plus") {
                model.addDebtor(person, on: split.id, of: block.id)
                newName = ""
            }
        }
        if !newName.trimmingCharacters(in: .whitespaces).isEmpty, named(newName) == nil {
            Button(
                "Aggiungi «\(newName.trimmingCharacters(in: .whitespaces))»", systemImage: "plus"
            ) {
                addNew()
            }
        }
    }

    @ViewBuilder
    private func row(_ status: DebtorStatus) -> some View {
        LabeledContent {
            if let expected = status.expected {
                MoneyText(money: expected)
                    .foregroundStyle(status.isShareWritten ? .primary : .secondary)
            }
        } label: {
            Text(model.person(status.personID)?.name ?? "Qualcuno")
            if let line = progress(status) {
                Text(line)
            }
        }
    }

    /// "restituiti 25,00 €", "mancano 25,00 €", or both.
    private func progress(_ status: DebtorStatus) -> String? {
        let format = { (money: Money) in money.amount.formatted(.currency(code: money.currency)) }
        var parts: [String] = []
        if status.refunded.amount > 0 { parts.append("restituiti \(format(status.refunded))") }
        if let missing = status.missing {
            parts.append(missing.amount > 0 ? "mancano \(format(missing))" : "saldato")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// People I already named that fit what I am typing and are not listed yet.
    private func suggested(listed: Set<UUID>) -> [Person] {
        let typed = newName.trimmingCharacters(in: .whitespaces)
        guard !typed.isEmpty else { return [] }
        return model.people.filter {
            !listed.contains($0.id) && $0.name.localizedStandardContains(typed)
        }
        .prefix(3).map { $0 }
    }

    /// Someone I already named exactly like this (case aside).
    private func named(_ name: String) -> Person? {
        let typed = name.trimmingCharacters(in: .whitespaces)
        return model.people.first { $0.name.localizedCaseInsensitiveCompare(typed) == .orderedSame }
    }

    private func addNew() {
        guard let person = named(newName) ?? model.addPerson(named: newName) else { return }
        model.addDebtor(person, on: split.id, of: block.id)
        newName = ""
    }

    private func startEditing(_ person: Person) {
        let written = split.advance?.debtors.first { $0.personID == person.id }?.share
        share = written.map { $0.amount.formatted(.number.grouping(.never)) } ?? ""
        editing = person
    }

    private func saveShare() {
        defer { editing = nil }
        guard let person = editing else { return }
        guard let value = AccountsModel.parseAmount(share),
            let money = try? Money(value, currency: currency)
        else {
            model.message = "Importo non valido: scrivi per esempio 25 o 12,50."
            return
        }
        model.setDebtorShare(money, for: person.id, on: split.id, of: block.id)
    }
}
