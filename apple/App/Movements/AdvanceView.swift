import SpiccioliCore
import SwiftUI

/// How I divide an expense I paid for others too.
enum AdvanceChoice: CaseIterable, Hashable {
    case equalSplit, myPart, unknown

    /// Nil: I paid only for me.
    init?(_ advance: Advance?) {
        switch advance?.mode {
        case nil: return nil
        case .equalSplit: self = .equalSplit
        case .myPart: self = .myPart
        case .unknown: self = .unknown
        }
    }

    var label: String {
        switch self {
        case .equalSplit: "Parti uguali"
        case .myPart: "La mia parte"
        case .unknown: "Non so ancora"
        }
    }

    /// The advance this choice starts from on an expense of `paid` (positive): divided by 2,
    /// or my part half of it.
    func advance(paid: Money) -> Advance {
        switch self {
        case .equalSplit: Advance(mode: .equalSplit(parts: 2))
        case .myPart: Advance(mode: .myPart(Advances.proposedMyPart(paid: paid)))
        case .unknown: Advance(mode: .unknown)
        }
    }
}

/// Anticipo ("Ho pagato anche per altri"): on one expense split, how I divide it, my share and
/// what they owe me, who owes me and what each gave back, the refunds that came, and closing it.
/// The numbers come from the Core (`Advances`): the view only shows them. Every change is saved
/// at once.
struct AdvanceView: View {
    let model: MovementsModel
    let categories: CategoriesModel
    let accounts: AccountsModel
    let movementID: UUID
    let splitID: UUID
    /// "Parte 2" when the movement has several pieces.
    let pieceName: String?
    @State private var myPart = ""
    @State private var newName = ""
    @State private var editing: Person?
    @State private var share = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let block = model.block(id: movementID),
            let split = block.splits.first(where: { $0.id == splitID })
        {
            content(block, split)
        } else {
            EmptyState(title: "Spesa non più disponibile", text: "Torna indietro.")
        }
    }

    private func content(_ block: MovementBlock, _ split: Split) -> some View {
        let paid = paid(split, block)
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                MovementHeader(
                    look: categories.look(of: [split]),
                    title: [block.movement.displayTitle, pieceName].compactMap { $0 }
                        .joined(separator: " · "),
                    subtitle: block.subtitle(
                        amount: pieceName == nil ? nil : split.amount, accounts: accounts))
                if let message = model.message {
                    Text(message).typeStyle(.caption).card(.attention)
                }
                if split.advance == nil {
                    choices(block, split, paid: paid)
                } else {
                    if let status = model.advanceStatus(of: split, in: block) {
                        numbers(status, split)
                    }
                    division(block, split, paid: paid)
                    Text("Chi mi deve").typeStyle(.section).padding(.top, Spacing.small)
                    debtors(block, split)
                    refunds(split)
                    bottom(block, split)
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.small)
        }
        .scrollDismissesKeyboard(.immediately)
        .background(Palette.background)
        .screenTitle("Anticipo")
        .onAppear { showMyPart(split) }
        .onChange(of: split.advance) { showMyPart(split) }
        .alert(
            "La parte di \(editing?.name ?? "")",
            isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })
        ) {
            TextField("Importo (es. 25)", text: $share)
                #if os(iOS)
                    .keyboardType(.decimalPad)
                #endif
            Button("Salva") { saveShare(block, split) }
            Button("Annulla", role: .cancel) { editing = nil }
        }
    }

    // MARK: - No advance yet

    private func choices(_ block: MovementBlock, _ split: Split, paid: Money) -> some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Text("Come la dividi?").typeStyle(.cardTitle)
            Text("Poi aggiungi chi ti deve: ti dico quanto manca.").typeStyle(.caption)
            VStack(spacing: 0) {
                choice("Parti uguali", detail: "Divisa per 2, 3, 4…", symbol: "equal") {
                    save(AdvanceChoice.equalSplit.advance(paid: paid), block, split)
                }
                Divider().overlay(Palette.hairline)
                choice("Scrivo la mia parte", detail: "Il resto me lo devono", symbol: "pencil") {
                    save(AdvanceChoice.myPart.advance(paid: paid), block, split)
                }
                Divider().overlay(Palette.hairline)
                choice(
                    "Non so ancora", detail: "Segno solo chi mi deve", symbol: "questionmark"
                ) {
                    save(AdvanceChoice.unknown.advance(paid: paid), block, split)
                }
            }
        }
        .card()
    }

    private func choice(
        _ title: String, detail: String, symbol: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            ActionRowLabel(title: title, systemImage: symbol, detail: detail, opensPage: true)
        }
        .buttonStyle(.plain)
    }

    // MARK: - The numbers

    /// "La mia quota" and "Mi devono", how much came back, and where it stands.
    private func numbers(_ status: AdvanceStatus, _ split: Split) -> some View {
        let expected = status.expected?.amount ?? 0
        let progress = expected > 0 ? min(1, status.refunded.amount / expected) : 0
        return VStack(alignment: .leading, spacing: Spacing.medium) {
            HStack(alignment: .top) {
                bigNumber("La mia quota", status.myShare)
                bigNumber("Mi devono", status.expected)
            }
            if let expected = status.expected {
                ProgressBar(value: NSDecimalNumber(decimal: progress).doubleValue)
                Text("\(Text(format(status.refunded)).bold()) tornati su \(format(expected))")
                    .font(TypeStyle.caption.font)
                    .foregroundStyle(Palette.ink)
            }
            stateLine(status, split)
        }
        .card()
    }

    private func bigNumber(_ title: String, _ money: Money?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(AppFont.text(12, weight: .bold, relativeTo: .caption))
                .foregroundStyle(Palette.muted)
            if let money {
                HeroAmount(money: money, size: 30)
            } else {
                Text("?").font(AppFont.display(30))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func stateLine(_ status: AdvanceStatus, _ split: Split) -> some View {
        switch status.state {
        case .open:
            Text(status.isProvisional ? "Aperto · il mese è provvisorio" : "Aperto")
                .typeStyle(.caption)
        case .settled:
            Pill(title: "Saldato", tone: .positive)
        case .closed:
            Text(
                "Chiuso il "
                    + (split.advance?.closedOn?.startOfDay().formatted(
                        .dateTime.day().month(.abbreviated)) ?? "")
            )
            .typeStyle(.caption)
        case .none:
            EmptyView()
        }
    }

    // MARK: - How I divide it

    private func division(_ block: MovementBlock, _ split: Split, paid: Money) -> some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            PillSegmented(
                selection: Binding(
                    get: { AdvanceChoice(split.advance) ?? .equalSplit },
                    set: { save(keepingDebtors($0.advance(paid: paid), split), block, split) }),
                options: AdvanceChoice.allCases, title: \.label)
            switch split.advance?.mode {
            case .equalSplit(let parts):
                let fewest = max(2, (split.advance?.debtors.count ?? 0) + 1)
                HStack {
                    Text("Diviso per").typeStyle(.strong)
                    Spacer()
                    Button("Una parte in meno", systemImage: "minus") {
                        setParts(parts - 1, block, split)
                    }
                    .buttonStyle(.icon)
                    .disabled(parts <= fewest)
                    Text("\(parts)")
                        .font(AppFont.display(26).monospacedDigit())
                        .frame(minWidth: 40)
                    Button("Una parte in più", systemImage: "plus") {
                        setParts(parts + 1, block, split)
                    }
                    .buttonStyle(.icon)
                    .disabled(parts >= 50)
                }
                .card()
            case .myPart(let part):
                HStack(spacing: Spacing.small) {
                    Text("La mia parte").typeStyle(.strong)
                    Spacer()
                    AmountField(text: $myPart, currency: part.currency)
                        .onSubmit { saveMyPart(block, split, currency: part.currency) }
                    if AccountsModel.parseAmount(myPart) != part.amount {
                        // The decimal keypad has no Return key: save by hand.
                        Button("Salva la mia parte", systemImage: "checkmark") {
                            saveMyPart(block, split, currency: part.currency)
                        }
                        .buttonStyle(.icon(.small))
                    }
                }
                .card()
            case .unknown, nil:
                EmptyView()
            }
        }
    }

    // MARK: - Who owes me

    private func debtors(_ block: MovementBlock, _ split: Split) -> some View {
        let statuses = model.debtorStatus(of: split, in: block)
        let listed = Set(statuses.map(\.personID))
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(statuses.enumerated()), id: \.element.personID) { index, status in
                debtorRow(status, index: index)
                    .contextMenu { debtorMenu(status, block, split) }
                Divider().overlay(Palette.hairline)
            }
            HStack(spacing: Spacing.medium) {
                Image(systemName: "plus")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Palette.accent)
                    .frame(width: 42)
                TextField("Aggiungi chi mi deve", text: $newName)
                    .font(AppFont.text(15, weight: .semibold))
                    .submitLabel(.done)
                    .onSubmit { addNew(block, split) }
            }
            .rowPadding()
            let offered = suggested(listed: listed)
            let typed = newName.trimmingCharacters(in: .whitespaces)
            if !offered.isEmpty || (!typed.isEmpty && named(typed) == nil) {
                FlowLayout {
                    ForEach(offered) { person in
                        Button {
                            model.addDebtor(person, on: split.id, of: block.id)
                            newName = ""
                        } label: {
                            Chip(title: person.name, systemImage: "plus", style: .soft)
                        }
                        .buttonStyle(.plain)
                    }
                    if !typed.isEmpty && named(typed) == nil {
                        Button {
                            addNew(block, split)
                        } label: {
                            Chip(title: "Aggiungi «\(typed)»", systemImage: "plus", style: .dashed)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.bottom, Spacing.medium)
            }
        }
        .card(padding: Spacing.regular)
    }

    /// An initial on a pastel, the name, "restituiti … · mancano …", and the share (a lime
    /// "✓" once it all came back).
    private func debtorRow(_ status: DebtorStatus, index: Int) -> some View {
        let name = model.person(status.personID)?.name ?? "Qualcuno"
        return HStack(spacing: Spacing.medium) {
            Text(name.prefix(1).uppercased())
                .font(AppFont.display(18))
                .foregroundStyle(Palette.ink)
                .frame(width: 42, height: 42)
                .background(
                    CategoryPastel.allCases[index % CategoryPastel.allCases.count].color,
                    in: .rect(cornerRadius: Radius.badge))
            VStack(alignment: .leading, spacing: 2) {
                Text(name).typeStyle(.strong)
                if let line = progress(status) {
                    Text(line).typeStyle(.caption)
                }
            }
            Spacer(minLength: Spacing.small)
            if let expected = status.expected {
                if status.missing?.amount == 0 {
                    Pill(title: "✓ \(format(expected))", tone: .positive)
                } else {
                    MoneyText(money: expected)
                        .font(AppFont.text(15, weight: .bold))
                        .foregroundStyle(status.isShareWritten ? Palette.ink : Palette.muted)
                }
            }
        }
        .rowPadding()
        .contentShape(.rect)
    }

    @ViewBuilder
    private func debtorMenu(_ status: DebtorStatus, _ block: MovementBlock, _ split: Split)
        -> some View
    {
        if split.advance?.mode != .unknown, let person = model.person(status.personID) {
            Button("Scrivi la parte", systemImage: "pencil") { startEditing(person, split) }
        }
        if status.isShareWritten {
            Button("Parte uguale agli altri", systemImage: "equal") {
                model.setDebtorShare(nil, for: status.personID, on: split.id, of: block.id)
            }
        }
        Button("Togli", systemImage: "person.badge.minus", role: .destructive) {
            model.removeDebtor(status.personID, on: split.id, of: block.id)
        }
    }

    /// "restituiti 25,00 €", "mancano 25,00 €", or both.
    private func progress(_ status: DebtorStatus) -> String? {
        var parts: [String] = []
        if status.refunded.amount > 0 { parts.append("restituiti \(format(status.refunded))") }
        if let missing = status.missing, missing.amount > 0 {
            parts.append("mancano \(format(missing))")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: - Refunds and closing

    @ViewBuilder
    private func refunds(_ split: Split) -> some View {
        let refunds = model.refunds(of: split.id)
        if !refunds.isEmpty {
            Text("Rimborsi arrivati").typeStyle(.section).padding(.top, Spacing.small)
            VStack(spacing: 0) {
                ForEach(refunds, id: \.refundSplitID) { refund in
                    if refund.refundSplitID != refunds.first?.refundSplitID {
                        Divider().overlay(Palette.hairline)
                    }
                    NavigationLink(value: refund.movement.id) {
                        HStack(spacing: Spacing.medium) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(refund.movement.displayTitle).typeStyle(.strong)
                                Text(
                                    refund.movement.date.startOfDay().formatted(
                                        .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                                )
                                .typeStyle(.caption)
                            }
                            Spacer()
                            MoneyText(money: refund.amount, tone: .flow)
                                .font(AppFont.text(15, weight: .bold))
                            Chevron()
                        }
                        .rowPadding()
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .card(padding: Spacing.regular)
        }
    }

    @ViewBuilder
    private func bottom(_ block: MovementBlock, _ split: Split) -> some View {
        switch model.advanceStatus(of: split, in: block)?.state {
        case .open:
            Button("Chiudi: il resto è mio") {
                model.closeAdvance(on: split.id, of: block.id, closed: true)
            }
            .buttonStyle(.ghost(.regular, fullWidth: true))
            .padding(.top, Spacing.small)
        case .closed:
            Button("Riapri") {
                model.closeAdvance(on: split.id, of: block.id, closed: false)
            }
            .buttonStyle(.ghost(.regular, fullWidth: true))
            .padding(.top, Spacing.small)
        default:  // settled, nothing to say
            EmptyView()
        }
        Button("Non era per altri") {
            save(nil, block, split)
            dismiss()
        }
        .font(AppFont.text(14, weight: .semibold))
        .foregroundStyle(Palette.muted)
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Saving

    private func paid(_ split: Split, _ block: MovementBlock) -> Money {
        (try? Money(
            -Advances.baseAmount(of: split, in: block.movement),
            currency: block.movement.baseAmount.currency)) ?? split.amount
    }

    /// A new choice keeps who owes me: with "don't know yet" only their names, divided by
    /// enough parts for all of them.
    private func keepingDebtors(_ advance: Advance, _ split: Split) -> Advance {
        var advance = advance
        guard let debtors = split.advance?.debtors, !debtors.isEmpty else { return advance }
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

    private func save(_ advance: Advance?, _ block: MovementBlock, _ split: Split) {
        model.setAdvance(advance, on: split.id, of: block.id)
    }

    private func setParts(_ parts: Int, _ block: MovementBlock, _ split: Split) {
        guard var advance = split.advance else { return }
        advance.mode = .equalSplit(parts: parts)
        save(advance, block, split)
    }

    private func saveMyPart(_ block: MovementBlock, _ split: Split, currency: String) {
        guard let value = AccountsModel.parseAmount(myPart),
            let part = try? Money(value, currency: currency)
        else {
            model.message = "Importo non valido: scrivi per esempio 25 o 12,50."
            return
        }
        var advance = split.advance ?? Advance(mode: .myPart(part))
        advance.mode = .myPart(part)
        save(advance, block, split)
    }

    private func showMyPart(_ split: Split) {
        if case .myPart(let part) = split.advance?.mode {
            myPart = part.amount.formatted(.number.grouping(.never))
        }
    }

    /// People I already named and have not listed: those fitting what I type, else the
    /// first few.
    private func suggested(listed: Set<UUID>) -> [Person] {
        let typed = newName.trimmingCharacters(in: .whitespaces)
        return model.people.filter {
            !listed.contains($0.id) && (typed.isEmpty || $0.name.localizedStandardContains(typed))
        }
        .prefix(typed.isEmpty ? 5 : 3).map { $0 }
    }

    /// Someone I already named exactly like this (case aside).
    private func named(_ name: String) -> Person? {
        let typed = name.trimmingCharacters(in: .whitespaces)
        return model.people.first { $0.name.localizedCaseInsensitiveCompare(typed) == .orderedSame }
    }

    private func addNew(_ block: MovementBlock, _ split: Split) {
        guard !newName.trimmingCharacters(in: .whitespaces).isEmpty,
            let person = named(newName) ?? model.addPerson(named: newName)
        else { return }
        model.addDebtor(person, on: split.id, of: block.id)
        newName = ""
    }

    private func startEditing(_ person: Person, _ split: Split) {
        let written = split.advance?.debtors.first { $0.personID == person.id }?.share
        share = written.map { $0.amount.formatted(.number.grouping(.never)) } ?? ""
        editing = person
    }

    private func saveShare(_ block: MovementBlock, _ split: Split) {
        defer { editing = nil }
        guard let person = editing else { return }
        guard let value = AccountsModel.parseAmount(share),
            let money = try? Money(value, currency: block.movement.baseAmount.currency)
        else {
            model.message = "Importo non valido: scrivi per esempio 25 o 12,50."
            return
        }
        model.setDebtorShare(money, for: person.id, on: split.id, of: block.id)
    }

    private func format(_ money: Money) -> String {
        money.amount.formatted(.currency(code: money.currency))
    }
}
