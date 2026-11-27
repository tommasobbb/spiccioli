import SpiccioliCore
import SwiftUI

/// The weekly ritual, one step at a time, each left out when there is nothing to do. Every step
/// reuses what exists: the Inbox rows, the suggestion cards, the Satispay import, the summary
/// chart. Development screen: the logic is in `WeekReview` (Core) and `WeekReviewModel`.
struct WeekReviewView: View {
    let model: WeekReviewModel
    let movements: MovementsModel
    let categories: CategoriesModel
    let rules: RulesModel
    let accounts: AccountsModel
    let imports: SatispayImports
    @State private var current: WeekReviewStep.Kind = .satispay
    @State private var pickingFile = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let step = model.step(from: current)
        NavigationStack {
            List {
                content(of: step)
            }
            .navigationTitle(title(of: step))
            .navigationDestination(for: UUID.self) { id in
                MovementDetailView(
                    model: movements, categories: categories, rules: rules, accounts: accounts,
                    id: id)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Chiudi") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if step.kind == .done {
                        Button("Fine") { dismiss() }
                    } else {
                        Button("Avanti") { current = model.next(after: step.kind) }
                    }
                }
            }
            .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.satispayExport]) {
                if case .success(let url) = $0 { Task { await imports.receive(url) } }
            }
        }
    }

    private func title(of step: WeekReviewStep) -> String {
        switch step.kind {
        case .inbox: "Da classificare"
        case .suggestions: "Da confermare"
        case .satispay: "Satispay"
        case .openDebts: "Anticipi aperti"
        case .summary: "La settimana"
        case .done: "Settimana chiusa"
        }
    }

    @ViewBuilder
    private func content(of step: WeekReviewStep) -> some View {
        switch step {
        case .inbox(let blocks):
            inbox(blocks)
        case .suggestions(let suggestions):
            Section {
                ForEach(suggestions) { suggestion in
                    SuggestionRow(suggestion: suggestion, model: movements, accounts: accounts)
                }
            } footer: {
                Text("Unioni, giroconti e rimborsi da dire sì o no.")
            }
        case .satispay:
            Section {
                Text("Hai importato Satispay questa settimana?")
                Button("Importa da Satispay", systemImage: "square.and.arrow.down") {
                    pickingFile = true
                }
            } footer: {
                Text(
                    "Nell'app Satispay esporta i movimenti e aprili qui. "
                        + "Se l'hai già fatto, vai avanti.")
            }
        case .openDebts(let debts):
            ForEach(debts) { debt in
                openDebt(debt)
            }
        case .summary(let spending):
            weekSummary(spending.summary)
        case .done:
            ContentUnavailableView(
                "Settimana chiusa", systemImage: "checkmark.seal",
                description: Text("Settimana \(model.weekName): tutto a posto."))
        }
    }

    private func inbox(_ blocks: [MovementBlock]) -> some View {
        let new = blocks.filter { $0.movement.review == .new }.map(\.id)
        return Section {
            ForEach(blocks) { block in
                InboxRow(
                    block: block, model: movements, categories: categories, accounts: accounts)
            }
        } header: {
            HStack {
                Text("Fino a domenica (\(blocks.count))")
                Spacer()
                if !new.isEmpty {
                    Button("Conferma tutti (\(new.count))") { movements.confirmAll(new) }
                        .font(.footnote)
                        .textCase(nil)
                }
            }
        }
    }

    private func openDebt(_ debt: OpenDebt) -> some View {
        Section {
            ForEach(debt.movementIDs, id: \.self) { id in
                if let block = model.block(id) {
                    NavigationLink(value: id) {
                        MovementRow(block: block, categories: categories, accounts: accounts)
                    }
                }
            }
        } header: {
            HStack {
                Text(model.name(of: debt.personID))
                Spacer()
                if debt.missing.amount > 0 { MoneyText(money: debt.missing) }
                if debt.hasUnknownShare { Text(debt.missing.amount > 0 ? "+ ?" : "?") }
            }
        } footer: {
            Text("Dal \(debt.since.startOfDay().formatted(.dateTime.day().month(.wide)))")
        }
    }

    @ViewBuilder
    private func weekSummary(_ summary: SpendingSummary) -> some View {
        Section {
            LabeledContent("Speso") { MoneyText(money: summary.totalExpenses) }
                .fontWeight(.semibold)
            LabeledContent("Entrate") { MoneyText(money: summary.totalIncome) }
            if summary.unclassifiedMovements > 0 {
                LabeledContent("Da classificare") { MoneyText(money: summary.unclassified) }
            }
        } header: {
            Text(model.weekName)
        } footer: {
            if summary.isProvisional {
                Text(
                    "Provvisorio: per una spesa pagata anche per altri non so ancora quanto torna.")
            }
        }
        if !summary.expenses.isEmpty {
            let top = Array(summary.expenses.prefix(3))
            Section("Categorie principali") {
                SpendingChart(totals: top, name: model.categoryName(of:))
                ForEach(top) { total in
                    LabeledContent(model.categoryName(of: total.categoryID)) {
                        MoneyText(money: total.amount)
                    }
                }
            }
        }
    }
}

/// The way into the ritual, on the Home. Put forward on Sunday and Monday, or while something
/// waits: then it is the one card with the neo-brutal accent, the mascot winking. The rest of the
/// week it is a quiet row. Takes plain values, so the design gallery shows it too.
struct WeekReviewCard: View {
    let weekName: String
    let pendingCount: Int
    let isProminent: Bool
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            if isProminent { prominent } else { quiet }
        }
        .buttonStyle(.plain)
    }

    private var pendingText: String? {
        switch pendingCount {
        case 0: nil
        case 1: "1 cosa da fare"
        default: "\(pendingCount) cose da fare"
        }
    }

    private var prominent: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            Text("\(weekName) · da fare").typeStyle(.label).foregroundStyle(Palette.ink)
            Text("Chiudi la settimana")
                .font(AppFont.display(22, relativeTo: .title2))
                .tracking(-0.2)
            Text(pendingText ?? "Un'occhiata alla settimana appena finita").typeStyle(.caption)
            HStack(spacing: 6) {
                Text("Inizia")
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .heavy))
            }
            .font(ButtonSize.small.font)
            .foregroundStyle(Palette.onAccent)
            .padding(.horizontal, ButtonSize.small.padding)
            .frame(height: ButtonSize.small.height)
            .background(Palette.accent, in: .capsule)
            .padding(.top, 6)
        }
        .padding(.trailing, 96)  // room for the mascot
        .card(pop: true)
        .overlay(alignment: .bottomTrailing) {
            Spicciolo(mood: .wink, size: 92)
                .padding(.trailing, 6)
                .offset(y: 6)
                .allowsHitTesting(false)
        }
    }

    private var quiet: some View {
        ActionRowLabel(
            title: "Chiudi la settimana", systemImage: "checkmark.seal",
            detail: [weekName, pendingText].compactMap(\.self).joined(separator: " · "),
            opensPage: true
        )
        .padding(.horizontal, Spacing.regular)
        .card(padding: 0)
    }
}
