import SpiccioliCore
import SwiftUI

/// The weekly ritual, one step per screen, each left out when there is nothing to do: on top ✕,
/// the steps bar and "3/5", the step's main action at the bottom, and a cobalt end with the
/// mascot. Every step reuses what exists: the suggestion cards, the Inbox rows and category
/// sheet, the Satispay import. The logic is in `WeekReview` (Core) and `WeekReviewModel`.
struct WeekReviewView: View {
    let model: WeekReviewModel
    let movements: MovementsModel
    let categories: CategoriesModel
    let rules: RulesModel
    let accounts: AccountsModel
    let imports: SatispayImports
    @State private var current: WeekReviewStep.Kind = .satispay
    @State private var pickingFile = false
    /// The movement whose category I am changing.
    @State private var picking: MovementBlock?
    @State private var confirmingSuggestions = false
    @State private var confirmingInbox = false
    @Environment(\.dismiss) private var dismiss
    @Environment(ToastCenter.self) private var toasts

    var body: some View {
        let step = model.step(from: current)
        NavigationStack {
            Group {
                if step.kind == .done { done } else { page(of: step) }
            }
            .navigationTitle("Chiudi la settimana")  // the back button's menu
            #if os(iOS)
                .toolbar(.hidden, for: .navigationBar)
            #endif
            .navigationDestination(for: UUID.self) { id in
                MovementDetailView(
                    model: movements, categories: categories, rules: rules, accounts: accounts,
                    id: id)
            }
            .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.satispayExport]) {
                if case .success(let url) = $0 { Task { await imports.receive(url) } }
            }
            .sheet(item: $picking) { block in
                InboxCategorySheet(
                    block: block, model: movements, categories: categories, rules: rules
                ) { picking = nil }
            }
        }
        #if os(macOS)
            .frame(minWidth: 440, minHeight: 680)
        #endif
        .toastOverlay(toasts)  // a full screen cover: the root's toasts are under it
        .onAppear { model.start() }
    }

    // MARK: A step

    private func page(of step: WeekReviewStep) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header(step.kind)
                content(of: step)
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.small)
            // An answered question or a confirmed row slides away.
            .animation(.snappy, value: step)
        }
        .background(Palette.background)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) { actions(of: step) }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.small)
                .background(Palette.background)
        }
    }

    /// ✕, the steps bar, "3/5".
    private func header(_ kind: WeekReviewStep.Kind) -> some View {
        let (number, total) = model.progress(of: kind)
        return HStack(spacing: Spacing.medium) {
            Button("Chiudi", systemImage: "xmark") { dismiss() }
                .buttonStyle(.icon)
            StepsBar(number: number, total: total)
        }
        .padding(.top, Spacing.tight)
        .padding(.bottom, Spacing.tight)
    }

    @ViewBuilder
    private func content(of step: WeekReviewStep) -> some View {
        switch step {
        case .satispay: satispay
        case .suggestions(let suggestions): self.suggestions(suggestions)
        case .inbox(let blocks): inbox(blocks)
        case .openDebts(let debts): openDebts(debts)
        case .summary(let spending): summary(spending)
        case .done: EmptyView()
        }
    }

    @ViewBuilder
    private func actions(of step: WeekReviewStep) -> some View {
        switch step {
        case .satispay:
            Button("Importa il file", systemImage: "doc") { pickingFile = true }
                .buttonStyle(.primary(.regular, fullWidth: true))
            Button("Non l'ho usato, avanti") {
                model.markWithoutSatispay()
                advance(from: .satispay)
            }
            .buttonStyle(.ghost(.regular, fullWidth: true))
        case .suggestions(let suggestions):
            Button("Conferma tutti e avanti") { confirmingSuggestions = true }
                .buttonStyle(.primary(.regular, fullWidth: true))
                .confirmationDialog(
                    suggestions.count == 1
                        ? "Confermare la proposta?" : "Confermare \(suggestions.count) proposte?",
                    isPresented: $confirmingSuggestions, titleVisibility: .visible
                ) {
                    Button("Conferma e vai avanti") {
                        model.acceptAll(suggestions)
                        advance(from: .suggestions)
                    }
                }
            Button("Salta") { advance(from: .suggestions) }
                .buttonStyle(.ghost(.regular, fullWidth: true))
        case .summary:
            Button("Chiudi la settimana") { current = .done }
                .buttonStyle(.primary(.regular, fullWidth: true))
        case .inbox, .openDebts, .done:
            Button("Avanti") { advance(from: step.kind) }
                .buttonStyle(.primary(.regular, fullWidth: true))
        }
    }

    private func advance(from kind: WeekReviewStep.Kind) {
        current = model.next(after: kind)
    }

    /// The step's title, with the week above it or a line under it.
    private func title(
        _ title: String, eyebrow: String? = nil, subtitle: String? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let eyebrow {
                Text(eyebrow).typeStyle(.label).textCase(.uppercase)
                    .foregroundStyle(Palette.muted)
            }
            Text(title).typeStyle(.title)
            if let subtitle {
                Text(subtitle).typeStyle(.body).foregroundStyle(Palette.muted)
            }
        }
        .padding(.bottom, 2)
    }

    // MARK: Satispay

    /// Satispay is not linked, so the ritual asks once a week. The step leaves on its own when
    /// the import's movements arrive.
    private var satispay: some View {
        VStack(spacing: 14) {
            Spicciolo(mood: .think, size: 150)
                .overlay(alignment: .topLeading) {
                    Doodle.receipt(size: 40).rotationEffect(.degrees(-14)).offset(x: -64, y: 20)
                }
                .overlay(alignment: .topTrailing) {
                    Doodle.sparkle(size: 24).offset(x: 44, y: 4)
                }
                .padding(.top, 20)
            Text("Hai usato Satispay questa settimana?")
                .font(AppFont.display(32, relativeTo: .largeTitle))
                .tracking(-1)
            Text(
                "Nell'app Satispay esporta i movimenti e aprili con spiccioli. Ci metti 20 secondi."
            )
            .typeStyle(.body)
            .foregroundStyle(Palette.muted)
            .frame(maxWidth: 300)
            if let outcome = imports.outcome {
                Banner(tone: outcome.hasProblems ? .attention : .success, title: outcome.text)
                    .multilineTextAlignment(.leading)
            } else if let last = model.lastSatispayImport {
                Text("\(Text("Ultimo import:").bold()) \(last)")
                    .typeStyle(.caption)
                    .card()
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    // MARK: Suggestions

    private func suggestions(_ suggestions: [Suggestion]) -> some View {
        Group {
            title(
                suggestions.count == 1
                    ? "Ho notato una cosa" : "Ho notato \(suggestions.count) cose",
                eyebrow: model.weekName, subtitle: "Dimmi se ho capito bene.")
            ForEach(suggestions) { suggestion in
                SuggestionRow(suggestion: suggestion, model: movements, accounts: accounts)
                    .card()
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
    }

    // MARK: Inbox

    /// What is still to look at up to Sunday, older weeks too. ✓ confirms, the chip changes
    /// the category, "Conferma tutti" confirms the new ones (the ones to look at again stay).
    private func inbox(_ blocks: [MovementBlock]) -> some View {
        let new = blocks.filter { $0.movement.review == .new }.map(\.id)
        return Group {
            title(
                blocks.count == 1 ? "Ancora uno da guardare" : "Ancora \(blocks.count) da guardare")
            HStack {
                Text("Movimenti fino a \(model.sundayName).")
                    .typeStyle(.body).foregroundStyle(Palette.muted)
                Spacer()
                if !new.isEmpty {
                    Button("Conferma tutti", systemImage: "checkmark") { confirmingInbox = true }
                        .buttonStyle(.primary(.small))
                        .confirmationDialog(
                            "Confermare \(new.count) movimenti?", isPresented: $confirmingInbox,
                            titleVisibility: .visible
                        ) {
                            Button("Conferma tutti (\(new.count))") { movements.confirmAll(new) }
                        } message: {
                            Text("Quelli da rivedere restano.")
                        }
                }
            }
            DividedRows {
                ForEach(blocks) { block in
                    inboxRow(block)
                }
            }
            .card()
        }
    }

    private func inboxRow(_ block: MovementBlock) -> some View {
        let canPick = InboxCategorySheet.categoryKind(of: block) != nil
        return InboxRow(
            block: block, model: movements, categories: categories, accounts: accounts,
            onPickCategory: canPick ? { picking = block } : nil
        )
        .transition(.opacity)
        .contextMenu {
            Button("Conferma", systemImage: "checkmark") { movements.confirm(block.id) }
            if canPick {
                Button("Cambia categoria", systemImage: "folder") { picking = block }
            }
        }
    }

    // MARK: Who owes me

    /// A gentle reminder of the money to get back. A row opens the oldest expense, where the
    /// advance is: settling happens there (an advance closes per expense, not per person).
    private func openDebts(_ debts: [OpenDebt]) -> some View {
        let unknown = debts.contains(where: \.hasUnknownShare)
        return Group {
            title(
                model.owed(debts).map { "Ti devono \($0.shown())" } ?? "Ti devono ancora",
                subtitle: unknown
                    ? "Su qualche spesa non so ancora quanto. Te lo ricordo io."
                    : "Te lo ricordo io, così non devi tenerlo a mente.")
            DividedRows {
                ForEach(Array(debts.enumerated()), id: \.element.id) { index, debt in
                    debtRow(
                        debt, tint: CategoryPastel.allCases[index % CategoryPastel.allCases.count])
                }
            }
            .card()
        }
    }

    @ViewBuilder
    private func debtRow(_ debt: OpenDebt, tint: CategoryPastel) -> some View {
        let name = model.name(of: debt.personID)
        let label = HStack(spacing: Spacing.medium) {
            Text(debt.personID == nil ? "?" : String(name.prefix(1)).uppercased())
                .font(AppFont.display(17, relativeTo: .headline))
                .foregroundStyle(tint.symbol)
                .frame(width: 42, height: 42)
                .background(tint.badge, in: .rect(cornerRadius: Radius.badge))
            VStack(alignment: .leading, spacing: 2) {
                Text("\(name) · \(amount(of: debt))").typeStyle(.strong)
                Text(detail(of: debt)).typeStyle(.caption).foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 0)
            Chevron()
        }
        .rowPadding()
        .contentShape(.rect)
        if let oldest = debt.movementIDs.first {
            NavigationLink(value: oldest) { label }.buttonStyle(.plain)
        } else {
            label
        }
    }

    /// "30,00 €", "30,00 € + ?" or "?" when I don't know their share yet.
    private func amount(of debt: OpenDebt) -> String {
        guard debt.missing.amount > 0 else { return "?" }
        return debt.missing.shown() + (debt.hasUnknownShare ? " + ?" : "")
    }

    /// "Cena da Mario e altre 2 · dal 23 nov".
    private func detail(of debt: OpenDebt) -> String {
        let since = "dal " + debt.since.startOfDay().formatted(.dateTime.day().month(.abbreviated))
        guard let first = debt.movementIDs.first, let title = model.title(of: first) else {
            return since
        }
        let others = debt.movementIDs.count - 1
        let what =
            switch others {
            case 0: title
            case 1: "\(title) e un'altra"
            default: "\(title) e altre \(others)"
            }
        return "\(what) · \(since)"
    }

    // MARK: The week

    /// The reward at the end: what the week cost, day by day, and the three largest categories.
    private func summary(_ spending: WeekSpending) -> some View {
        let summary = spending.summary
        return Group {
            title("La tua settimana", eyebrow: model.weekName)
            VStack(alignment: .leading, spacing: 0) {
                Text("Speso")
                    .font(AppFont.text(13, weight: .bold, relativeTo: .subheadline))
                    .opacity(0.85)
                HeroAmount(money: summary.totalExpenses, size: 52)
                    .padding(.top, 6)
                if let note = summary.voucherExpenses.vouchersNote {
                    HeroLabel(note).padding(.top, 2)
                }
                HStack(spacing: 6) {
                    if let change = model.change(of: spending), change.amount != 0 {
                        comparison(change)
                    }
                    if summary.isProvisional { Pill(title: "Provvisorio", tone: .plain) }
                }
                .padding(.top, 10)
                MonthColumns(
                    columns: spending.days.enumerated().map { index, money in
                        MonthColumn(
                            id: index, label: WeekReviewModel.dayLabels[index], value: money.amount)
                    },
                    height: 80, onAccent: true
                )
                .padding(.top, 14)
            }
            .card(.accent, padding: 20)
            .overlay(alignment: .topTrailing) { Doodle.sparkle().padding(Spacing.regular) }
            if !summary.expenses.isEmpty {
                DividedRows {
                    ForEach(summary.expenses.prefix(3)) { total in
                        HStack(spacing: 10) {
                            CategoryBadge(
                                look: categories.look(of: total.categoryID) ?? .unclassified,
                                size: .small)
                            Text(model.categoryName(of: total.categoryID)).typeStyle(.body)
                            Spacer()
                            MoneyText(money: total.amount)
                        }
                        .padding(.vertical, 9)
                    }
                }
                .card()
            }
        }
    }

    /// "↓ 40,00 € meno della settimana prima" in lime (spending less is good news), "↑ …"
    /// in white: never red. In euro, as on the Home.
    private func comparison(_ change: Money) -> some View {
        let less = change.isNegative
        let amount = (less ? -change : change).shown()
        return Pill(
            title: less
                ? "↓ \(amount) meno della settimana prima"
                : "↑ \(amount) più della settimana prima",
            tone: less ? .positive : .plain)
    }

    // MARK: The end

    /// A clear, happy end. No streak yet (v2): the pill names the week closed.
    private var done: some View {
        VStack(spacing: 14) {
            Spicciolo(mood: .party, size: 180)
                .background(alignment: .top) {
                    Doodle.confetti(width: 330).offset(y: -40)
                }
            Text("Settimana chiusa!")
                .font(AppFont.display(46, relativeTo: .largeTitle))
                .tracking(-1.4)
            Text(handledText)
                .font(AppFont.text(17))
                .opacity(0.9)
                .frame(maxWidth: 290)
            Pill(title: "\(model.weekName) ✓")
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(Palette.onAccent)
        .padding(.horizontal, Spacing.screen)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.accent)
        .onAppear {
            model.close()
            toasts.play(.success)
        }
        .safeAreaInset(edge: .bottom) {
            Button("Torna alla home") { dismiss() }
                .buttonStyle(.positive(.regular, fullWidth: true))
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.small)
        }
        .background(Palette.accent.ignoresSafeArea())
    }

    private var handledText: String {
        let later = "Ci vediamo domenica prossima."
        switch model.handledCount {
        case 0: return "Era già tutto a posto. \(later)"
        case 1: return "Hai sistemato una cosa. \(later)"
        case let count: return "Hai sistemato \(count) cose. \(later)"
        }
    }
}

/// The way into the ritual, on the Home. Put forward on Sunday and Monday, or while something
/// waits: then it is the one card with the neo-brutal accent, the mascot winking. The rest of the
/// week it is a quiet row, and once the week is closed it says so until the next one. Takes plain
/// values, so the design gallery shows it too.
struct WeekReviewCard: View {
    let weekName: String
    let pendingCount: Int
    let isProminent: Bool
    var isClosed = false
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
            title: isClosed ? "Settimana chiusa" : "Chiudi la settimana",
            systemImage: isClosed ? "checkmark.seal.fill" : "checkmark.seal",
            detail: isClosed
                ? "\(weekName) ✓"
                : [weekName, pendingText].compactMap(\.self).joined(separator: " · "),
            tint: isClosed ? .lime : .peach,
            opensPage: true
        )
        .padding(.horizontal, Spacing.regular)
        .card(padding: 0)
    }
}
