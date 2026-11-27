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
    let accounts: AccountsModel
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

    init(model: MovementsModel, accounts: AccountsModel, block: MovementBlock, split: Split) {
        self.model = model
        self.accounts = accounts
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
        let rest = allocations.flatMap { try? Advances.unmatched(of: refund, after: $0) }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let message = model.message {
                    Text(message).typeStyle(.caption).card(.attention)
                }
                hero
                Text("Di cosa è?")
                    .font(AppFont.display(26, relativeTo: .title))
                    .tracking(-0.6)
                    .foregroundStyle(Palette.ink)
                    .padding(.top, Spacing.tight)
                if !open.isEmpty {
                    Text("Anticipi aperti").typeStyle(.label)
                    candidatesCard(open)
                }
                Text("Spese recenti").typeStyle(.label)
                if recent.isEmpty {
                    Text("Nessuna spesa negli ultimi tre mesi.").typeStyle(.caption)
                } else {
                    candidatesCard(recent)
                }
                senderCard
                unmatched(rest)
                Button("Abbina") {
                    if let allocations,
                        model.matchRefund(split.id, of: block.id, to: allocations, from: sender)
                    {
                        dismiss()
                    }
                }
                .buttonStyle(.primary(.regular, fullWidth: true))
                .disabled(allocations == nil || chosen.isEmpty)
                .padding(.top, Spacing.small)
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.small)
        }
        .scrollDismissesKeyboard(.immediately)
        .background(Palette.background)
        .screenTitle("Rimborso")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
        }
    }

    /// "Luca ti ha mandato +30,00 €, dom 23 nov · Satispay".
    private var hero: some View {
        let movement = block.movement
        let name = sender.flatMap { model.person($0)?.name }
        return VStack(spacing: Spacing.tight) {
            Text(name.map { "\($0) ti ha mandato" } ?? "Ti sono arrivati")
                .font(AppFont.text(13, weight: .bold, relativeTo: .subheadline))
                .foregroundStyle(Palette.ink)
            // Money coming in: on lime, as every positive amount.
            HeroAmount(money: refund, size: 48, signed: true)
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 12)
                .padding(.vertical, 2)
                .background(Palette.positive, in: .rect(cornerRadius: 14))
            Text(
                [
                    movement.date.startOfDay().formatted(
                        .dateTime.weekday(.abbreviated).day().month(.abbreviated)),
                    accounts.account(id: movement.accountID)?.displayName,
                ]
                .compactMap { $0 }.joined(separator: " · ")
            )
            .typeStyle(.caption)
        }
        .frame(maxWidth: .infinity)
        .card()
    }

    private func candidatesCard(_ candidates: [RefundCandidate]) -> some View {
        VStack(spacing: 0) {
            ForEach(candidates) { candidate in
                if candidate.id != candidates.first?.id {
                    Divider().overlay(Palette.hairline)
                }
                row(candidate)
            }
        }
        .card(padding: Spacing.regular)
    }

    /// A circle that fills cobalt when chosen, the expense, what it still misses, its amount;
    /// with more than one chosen, how much of the refund pays this one back.
    @ViewBuilder
    private func row(_ candidate: RefundCandidate) -> some View {
        let isChosen = chosen.contains(candidate.id)
        Button {
            withAnimation(.snappy) { toggle(candidate.id) }
        } label: {
            HStack(spacing: Spacing.medium) {
                Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(isChosen ? Palette.accent : Palette.muted)
                VStack(alignment: .leading, spacing: 2) {
                    Text(candidate.movement.displayTitle).typeStyle(.strong).lineLimit(1)
                    Text(detail(of: candidate)).typeStyle(.caption).lineLimit(1)
                }
                Spacer(minLength: Spacing.small)
                MoneyText(money: candidate.split.amount)
                    .font(AppFont.text(15, weight: .bold))
            }
            .rowPadding()
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        if isChosen && chosen.count > 1 {
            HStack {
                Text("Paga indietro").typeStyle(.caption)
                Spacer()
                AmountField(
                    text: Binding(
                        get: { amounts[candidate.id] ?? "" }, set: { amounts[candidate.id] = $0 }),
                    currency: refund.currency)
            }
            .padding(.leading, 34)
            .padding(.bottom, Spacing.medium)
        }
    }

    /// "dom 23 nov · mancano 60,00 €".
    private func detail(of candidate: RefundCandidate) -> String {
        var parts = [
            candidate.movement.date.startOfDay().formatted(
                .dateTime.weekday(.abbreviated).day().month(.abbreviated))
        ]
        if let status = candidate.status, candidate.isOpen {
            if let missing = status.missing {
                parts.append("mancano " + format(missing))
            } else {
                parts.append("non so quanto")
            }
        }
        return parts.joined(separator: " · ")
    }

    /// "Da chi?": the people owing me on the chosen expenses first, nobody, or a new name.
    private var senderCard: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            Text("Da chi?").typeStyle(.cardTitle)
            FlowLayout {
                ForEach(model.possibleSenders(for: chosen)) { person in
                    senderChip(person.name, id: person.id)
                }
                senderChip("Non lo dico", id: nil)
            }
            HStack(spacing: Spacing.small) {
                TextField("Un altro nome", text: $newSender)
                    .font(AppFont.text(15, weight: .medium))
                    .submitLabel(.done)
                    .onSubmit(addSender)
                if !newSender.trimmingCharacters(in: .whitespaces).isEmpty {
                    Button("Aggiungi", action: addSender).buttonStyle(.ghost(.small))
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 42)
            .background(Palette.surface, in: .rect(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.ink.opacity(0.1))
            }
            Text("Conta per la sua parte nelle spese che ha restituito.").typeStyle(.caption)
        }
        .card()
    }

    private func senderChip(_ title: String, id: UUID?) -> some View {
        Button {
            sender = id
            senderChosen = true
        } label: {
            Chip(title: title, style: sender == id ? .selected : .normal)
        }
        .buttonStyle(.plain)
    }

    /// What is not matched, and what that means.
    private func unmatched(_ rest: Money?) -> some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            HStack {
                Text("Non abbinato").typeStyle(.strong)
                Spacer()
                if let rest {
                    MoneyText(money: rest).font(AppFont.text(15, weight: .bold))
                } else {
                    Pill(title: "Importo non valido", tone: .attention)
                }
            }
            Text(
                "La parte abbinata abbassa la spesa nel suo mese e nella sua categoria; "
                    + "quella non abbinata conta come un reso nel mese di oggi."
            )
            .typeStyle(.caption)
        }
        .card(rest.map { $0.amount < 0 } ?? true ? .attention : .surface)
    }

    private func addSender() {
        guard let person = model.addPerson(named: newSender) else { return }
        sender = person.id
        senderChosen = true
        newSender = ""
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

    private func format(_ money: Money) -> String {
        money.amount.formatted(.currency(code: money.currency))
    }
}
