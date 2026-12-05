import SpiccioliCore
import SwiftUI

/// The Inbox: first the questions with a yes or no (Da confermare), then the movements I have
/// not looked at yet, each with what a rule says it is (Da vedere). ✓ confirms; the chip
/// changes the category, and can make a rule of it ("Ricordalo").
/// The logic is in `Inbox` (Core) and `MovementsModel`.
struct InboxView: View {
    let model: MovementsModel
    let categories: CategoriesModel
    let rules: RulesModel
    let accounts: AccountsModel
    /// Opens the Movimenti tab, from the empty Inbox.
    let showMovements: () -> Void
    /// "Rinnova" on an expired bank permission opens Banche.
    let showBanks: () -> Void
    /// The movement whose category I am changing.
    @State private var picking: MovementBlock?
    @State private var confirmingAll = false

    var body: some View {
        let inbox = model.inbox
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    SyncNoticesView(
                        notices: model.syncNotices.filter { !$0.isHeadsUp },
                        isRefreshing: model.isRefreshing, showBanks: showBanks)
                    if let message = model.message {
                        Banner(problem: message)
                    }
                    if model.hasLoaded && model.inboxCount == 0 {
                        empty
                    }
                    if !model.suggestions.isEmpty {
                        sectionTitle(
                            "Da confermare", count: model.suggestions.count, tone: .attention)
                        ForEach(model.suggestions) { suggestion in
                            SuggestionRow(suggestion: suggestion, model: model, accounts: accounts)
                                .card()
                                .transition(.move(edge: .trailing).combined(with: .opacity))
                        }
                    }
                    if !inbox.isEmpty {
                        sectionTitle("Da vedere", count: inbox.count, tone: .attention)
                        VStack(spacing: 0) {
                            ForEach(inbox) { block in
                                if block.id != inbox.first?.id {
                                    Divider().overlay(Palette.hairline)
                                }
                                row(block)
                            }
                        }
                        .card(padding: Spacing.regular)
                    }
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.small)
                // A confirmed row or an answered question slides away.
                .animation(.snappy, value: model.suggestions.map(\.id))
                .animation(.snappy, value: inbox.map(\.id))
            }
            .background(Palette.background)
            .refreshingBanks(model)
            .navigationTitle("Inbox")  // the back button's menu and the Mac's window
            #if os(iOS)
                // The title is in the page, as in the mockup: no bar on the root.
                .toolbar(.hidden, for: .navigationBar)
            #endif
            .navigationDestination(for: UUID.self) { id in
                MovementDetailView(
                    model: model, categories: categories, rules: rules, accounts: accounts, id: id)
            }
            .sheet(item: $picking) { block in
                InboxCategorySheet(
                    block: block, model: model, categories: categories, rules: rules
                ) { picking = nil }
            }
        }
    }

    /// "Inbox" with "Conferma tutti", then how many things wait. The button confirms the new
    /// movements after asking; the ones to look at again stay: they are there so that I look.
    private var header: some View {
        let count = model.confirmable.count
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Inbox").typeStyle(.title)
                    .overlay(alignment: .topTrailing) {
                        Doodle.sparkle(size: 18, fill: Palette.attention).offset(x: 20, y: 2)
                            .accessibilityHidden(true)
                    }
                Spacer()
                if count > 0 {
                    Button("Conferma tutti", systemImage: "checkmark") { confirmingAll = true }
                        .buttonStyle(.primary(.small))
                        .confirmationDialog(
                            "Confermare \(count) movimenti?", isPresented: $confirmingAll,
                            titleVisibility: .visible
                        ) {
                            Button("Conferma tutti (\(count))") { model.confirmAll() }
                        } message: {
                            Text("Quelli da rivedere restano nell'Inbox.")
                        }
                }
            }
            if model.inboxCount > 0 {
                HStack(spacing: Spacing.small) {
                    Spicciolo(mood: .think, size: 32).accessibilityHidden(true)
                    Text(
                        model.inboxCount == 1
                            ? "Una cosa da guardare." : "\(model.inboxCount) cose da guardare."
                    )
                    .typeStyle(.body)
                    .foregroundStyle(Palette.muted)
                }
                .padding(.top, 2)
            }
        }
        .padding(.top, Spacing.tight)
    }

    private func sectionTitle(_ title: String, count: Int, tone: Pill.Tone) -> some View {
        HStack(spacing: Spacing.small) {
            Text(title).typeStyle(.section)
            Pill(title: "\(count)", tone: tone)
        }
        .padding(.top, Spacing.small)
    }

    /// Nothing to look at: a reward, not a hole.
    private var empty: some View {
        VStack(spacing: Spacing.medium) {
            Spicciolo(mood: .sleepy, size: 130)
                .overlay(alignment: .topTrailing) { Doodle.sparkle(size: 24).offset(x: 26, y: -4) }
                .overlay(alignment: .bottomLeading) {
                    Doodle.sparkle(size: 18, fill: Palette.attention).offset(x: -22, y: -10)
                }
            Text("Tutto a posto.").typeStyle(.section)
            Text("Nessun movimento da guardare.")
                .typeStyle(.body)
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
            Button("Vedi i movimenti", action: showMovements)
                .buttonStyle(.ghost(.small))
                .padding(.top, Spacing.small)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
    }

    private func row(_ block: MovementBlock) -> some View {
        let canPick = InboxCategorySheet.categoryKind(of: block) != nil
        return InboxRow(
            block: block, model: model, categories: categories, accounts: accounts,
            onPickCategory: canPick ? { picking = block } : nil
        )
        .transition(.opacity)
        .contextMenu {
            Button("Conferma", systemImage: "checkmark") { model.confirm(block.id) }
            if canPick {
                Button("Cambia categoria", systemImage: "folder") { picking = block }
            }
        }
    }
}
