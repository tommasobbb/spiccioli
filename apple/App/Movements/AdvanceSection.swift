import SpiccioliCore
import SwiftUI

/// What I can say about an expense I paid for others too, in the picker.
enum AdvanceChoice: CaseIterable, Hashable {
    case none, equalSplit, myPart, unknown

    init(_ advance: Advance?) {
        switch advance?.mode {
        case nil: self = .none
        case .equalSplit: self = .equalSplit
        case .myPart: self = .myPart
        case .unknown: self = .unknown
        }
    }

    var label: String {
        switch self {
        case .none: "No, solo per me"
        case .equalSplit: "Diviso per N"
        case .myPart: "La mia parte è…"
        case .unknown: "Non so ancora"
        }
    }

    /// The advance this choice starts from on an expense of `paid` (positive): divided by 2,
    /// or my part half of it. Nil for "only for me".
    func advance(paid: Money) -> Advance? {
        switch self {
        case .none: nil
        case .equalSplit: Advance(mode: .equalSplit(parts: 2))
        case .myPart:
            Advance(
                mode: .myPart(try! Money((paid.amount / 2).rounded(2), currency: paid.currency)))
        case .unknown: Advance(mode: .unknown)
        }
    }
}

/// "Pagato anche per altri": on an expense, what I said (divided by N, my part, don't know
/// yet), what I expect back, what came back, my share and whether it is settled. The numbers
/// come from the Core (`Advances`): the view only shows them.
struct AdvanceSection: View {
    let model: MovementsModel
    let block: MovementBlock
    let split: Split
    /// "Parte 2" when the movement has several pieces.
    let pieceName: String?
    @State private var myPart = ""

    private var paid: Money {
        try! Money(
            -Advances.baseAmount(of: split, in: block.movement),
            currency: block.movement.baseAmount.currency)
    }

    var body: some View {
        let status = model.advanceStatus(of: split, in: block)
        Section {
            Picker(
                "Pagato anche per altri",
                selection: Binding(
                    get: { AdvanceChoice(split.advance) },
                    set: { save(keepingDebtors($0.advance(paid: paid))) })
            ) {
                ForEach(AdvanceChoice.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            switch split.advance?.mode {
            case .equalSplit(let parts):
                Stepper(
                    "Diviso per \(parts)",
                    value: Binding(
                        get: { parts },
                        set: { parts in
                            guard var advance = split.advance else { return }
                            advance.mode = .equalSplit(parts: parts)
                            save(advance)
                        }),
                    in: max(2, (split.advance?.debtors.count ?? 0) + 1)...50)
            case .myPart(let part):
                TextField("La mia parte (es. 25)", text: $myPart)
                    #if os(iOS)
                        .keyboardType(.decimalPad)
                    #endif
                    .onSubmit(saveMyPart)
                if AccountsModel.parseAmount(myPart) != part.amount {
                    // The decimal keypad has no Return key: save by hand.
                    Button("Salva la mia parte", systemImage: "checkmark", action: saveMyPart)
                }
            case .unknown, nil:
                EmptyView()
            }
            if split.advance != nil {
                DebtorRows(model: model, block: block, split: split)
            }
            if let status {
                numbers(status)
            }
            ForEach(model.refunds(of: split.id), id: \.refundSplitID) { refund in
                NavigationLink(value: refund.movement.id) {
                    LabeledContent {
                        MoneyText(money: refund.amount)
                    } label: {
                        Text("Rimborso: \(refund.movement.displayTitle)")
                        Text(
                            refund.movement.date.startOfDay().formatted(
                                date: .abbreviated, time: .omitted))
                    }
                }
            }
        } header: {
            Text(pieceName.map { "Per altri · \($0)" } ?? "Per altri")
        }
        .onAppear(perform: showMyPart)
        .onChange(of: split.advance) { showMyPart() }
    }

    @ViewBuilder
    private func numbers(_ status: AdvanceStatus) -> some View {
        if split.advance != nil {
            LabeledContent("Mi aspetto indietro") {
                if let expected = status.expected {
                    MoneyText(money: expected)
                } else {
                    Text("Non so ancora").foregroundStyle(.secondary)
                }
            }
        }
        LabeledContent("Tornato finora") { MoneyText(money: status.refunded) }
        LabeledContent {
            MoneyText(money: status.myShare)
        } label: {
            Text("La mia quota")
            Text("su \(paid.amount.formatted(.currency(code: paid.currency)))")
        }
        .fontWeight(.semibold)
        switch status.state {
        case .open:
            Label(
                status.isProvisional ? "Aperto · il mese è provvisorio" : "Aperto",
                systemImage: "hourglass")
            Button("Chiudi: il resto è mio", systemImage: "checkmark.seal") {
                model.closeAdvance(on: split.id, of: block.id, closed: true)
            }
        case .settled:
            Label("Saldato", systemImage: "checkmark.circle").foregroundStyle(.green)
        case .closed:
            Label(
                "Chiuso il "
                    + (split.advance?.closedOn?.startOfDay().formatted(
                        date: .abbreviated, time: .omitted) ?? ""),
                systemImage: "checkmark.seal.fill")
            Button("Riapri", systemImage: "arrow.uturn.backward") {
                model.closeAdvance(on: split.id, of: block.id, closed: false)
            }
        case .none:
            EmptyView()
        }
    }

    /// A new choice keeps who owes me: with "don't know yet" only their names, divided by
    /// enough parts for all of them.
    private func keepingDebtors(_ advance: Advance?) -> Advance? {
        guard var advance, let debtors = split.advance?.debtors, !debtors.isEmpty else {
            return advance
        }
        switch advance.mode {
        case .unknown:
            advance.debtors = debtors.map { Debtor(personID: $0.personID) }
        case .equalSplit(let parts):
            advance.mode = .equalSplit(parts: max(parts, debtors.count + 1))
            advance.debtors = debtors
        case .myPart:
            advance.debtors = debtors
        }
        return advance
    }

    private func save(_ advance: Advance?) {
        model.setAdvance(advance, on: split.id, of: block.id)
    }

    private func saveMyPart() {
        guard let value = AccountsModel.parseAmount(myPart),
            let part = try? Money(value, currency: paid.currency)
        else {
            model.message = "Importo non valido: scrivi per esempio 25 o 12,50."
            return
        }
        var advance = split.advance ?? Advance(mode: .myPart(part))
        advance.mode = .myPart(part)
        save(advance)
    }

    private func showMyPart() {
        if case .myPart(let part) = split.advance?.mode {
            myPart = part.amount.formatted(.number.grouping(.never))
        }
    }
}

extension Decimal {
    /// To `places` decimals, half away from zero.
    fileprivate func rounded(_ places: Int) -> Decimal {
        var value = self
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, places, .plain)
        return rounded
    }
}
