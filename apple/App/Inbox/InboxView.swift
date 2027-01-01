import SpiccioliCore
import SwiftUI

/// The movement on the Inbox's upper floor, as the page that opens from it. Its own type, so
/// only that page zooms: one opened from inside the detail (an UUID) is pushed as usual.
struct InboxMovementRoute: Hashable {
    let movementID: UUID
}

/// The Inbox, one thing at a time: on the upper floor a question to answer or a movement to
/// confirm, in its category's colour; on the sheet what comes after ("Poi"). A tap on a row
/// brings it up, "Dopo" sends the one on top to the end.
/// The logic is in `Inbox` and `InboxQueue` (Core) and in `MovementsModel`.
struct InboxView: View {
    let model: MovementsModel
    let categories: CategoriesModel
    let rules: RulesModel
    let accounts: AccountsModel
    /// Opens the Movimenti tab, from the empty Inbox.
    let showMovements: () -> Void
    /// "Rinnova" on an expired bank permission opens Banche.
    let showBanks: () -> Void
    /// My order while the Inbox is open: leaving the tab forgets it.
    @State private var queue = InboxQueue()
    /// The thing on top, once it has been there long enough to be read: the second tap of a
    /// double tap on "Giusta" must not confirm the next one.
    @State private var settledID: UUID?
    /// The movement whose category I am changing.
    @State private var picking: MovementBlock?
    @State private var confirmingAll = false
    @State private var scroll = ScrollPosition(edge: .top)

    var body: some View {
        let items = queue.ordered(model.waiting)
        NavigationStack {
            FloorScreen(title: "Inbox", floor: floor(of: items.first), waiting: items.count) {
                // Old and new overlap while one leaves and the other comes.
                ZStack(alignment: .topLeading) {
                    if let top = items.first {
                        onTop(top, isAlone: items.count == 1)
                            .allowsHitTesting(settledID == top.id)
                            .id(top.id)
                            .transition(
                                .asymmetric(
                                    insertion: .opacity,
                                    removal: .move(edge: .leading).combined(with: .opacity)))
                    }
                }
            } sheet: {
                sheet(items)
            } actions: {
                // An empty bar item would still draw its glass.
                if !model.confirmable.isEmpty {
                    ToolbarItem { confirmAllButton }
                }
            }
            .scrollPosition($scroll)
            .animation(.snappy, value: items.map(\.id))
            .refreshingBanks(model, hasBar: true)
            .task(id: items.first?.id) {
                guard let id = items.first?.id else { return }
                // A new thing on top cancels this wait: after a sync the movements show an
                // instant before the questions, which still go first.
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                queue.keepOnTop(id)
                settledID = id
            }
            .navigationDestination(for: InboxMovementRoute.self) { route in
                detail(of: route.movementID).zoomDestination(route)
            }
            .navigationDestination(for: UUID.self) { detail(of: $0) }
            .sheet(item: $picking) { block in
                InboxCategorySheet(
                    block: block, model: model, categories: categories, rules: rules
                ) { picking = nil }
            }
        }
        .zoomStack()
        .onDisappear { queue = InboxQueue() }
    }

    private func detail(of id: UUID) -> some View {
        MovementDetailView(
            model: model, categories: categories, rules: rules, accounts: accounts, id: id)
    }

    // MARK: Upper floor

    /// The colour of what is on top; grey for a question or no category.
    private func floor(of item: InboxItem?) -> Floor {
        switch item {
        case .movement(let block): .category(categories.look(of: block.splits))
        case .suggestion: .category(.unclassified)
        case nil: .plain
        }
    }

    /// Alone, there is nothing to put it after: no "Dopo".
    @ViewBuilder
    private func onTop(_ item: InboxItem, isAlone: Bool) -> some View {
        let later = isAlone ? nil : { queue.postpone(item.id) }
        switch item {
        case .suggestion(let suggestion):
            InboxTopSuggestion(
                words: SuggestionWords(suggestion, model: model, accounts: accounts),
                later: later,
                no: { model.dismiss(suggestion) },
                yes: { model.accept(suggestion) })
        case .movement(let block):
            InboxTopMovement(
                block: block, categories: categories, accounts: accounts, later: later,
                pickCategory: pickCategory(of: block), confirm: { model.confirm(block.id) })
        }
    }

    /// Nil when no category fits: a transfer, or several parts.
    private func pickCategory(of block: MovementBlock) -> (() -> Void)? {
        InboxCategorySheet.categoryKind(of: block) == nil ? nil : { picking = block }
    }

    /// Confirms the new movements after asking; the ones to look at again stay: they are there
    /// so that I look.
    private var confirmAllButton: some View {
        let count = model.confirmable.count
        return Button {
            confirmingAll = true
        } label: {
            Text("Conferma tutti").typeFont(.strong)
        }
        .confirmationDialog(
            "Confermare \(count) movimenti?", isPresented: $confirmingAll,
            titleVisibility: .visible
        ) {
            Button("Conferma tutti (\(count))") { model.confirmAll() }
        } message: {
            Text("Quelli da rivedere restano nell'Inbox.")
        }
    }

    // MARK: Sheet

    private func sheet(_ items: [InboxItem]) -> some View {
        VStack(alignment: .leading, spacing: 28) {
            SyncNoticesView(
                notices: model.syncNotices.filter { !$0.isHeadsUp }, showBanks: showBanks)
            if let message = model.message {
                Banner(problem: message)
            }
            if !items.isEmpty {
                next(Array(items.dropFirst()))
            } else if model.hasLoaded {
                EmptyState(
                    title: "Tutto visto", text: "Quando arriva un movimento nuovo, lo trovi qui.",
                    mood: .sleepy
                ) {
                    Button("Vedi i movimenti", action: showMovements).buttonStyle(.ghost(.small))
                }
                .padding(.top, 60)
            }
        }
    }

    private func next(_ items: [InboxItem]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            Text("Poi").typeStyle(.section)
            if items.isEmpty {
                Text("Nient'altro: questa è l'ultima.").typeStyle(.caption)
            }
            DividedRows {
                ForEach(items) { item in
                    row(item).transition(.opacity)
                }
            }
        }
    }

    private func row(_ item: InboxItem) -> some View {
        Button {
            queue.bringUp(item.id)
            withAnimation(.snappy) { scroll.scrollTo(edge: .top) }
        } label: {
            switch item {
            case .suggestion(let suggestion):
                InboxNextSuggestion(
                    words: SuggestionWords(suggestion, model: model, accounts: accounts))
            case .movement(let block):
                InboxNextMovement(block: block, categories: categories)
            }
        }
        .buttonStyle(.row)
        .accessibilityHint("Portala in alto")
        .contextMenu {
            if case .movement(let block) = item {
                InboxMovementMenu(
                    pickCategory: pickCategory(of: block), confirm: { model.confirm(block.id) })
            }
        }
    }
}
