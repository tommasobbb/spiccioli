import SpiccioliCore
import SwiftUI

/// Modifica Home: drag the cards to order them, take some off, add others. Nothing changes until
/// "Fatto".
struct HomeEditorView: View {
    let model: HomeLayoutModel
    let categories: CategoriesModel
    @State private var draft: HomeLayout
    @State private var pickingCategory = false
    @Environment(\.dismiss) private var dismiss

    init(model: HomeLayoutModel, categories: CategoriesModel) {
        self.model = model
        self.categories = categories
        _draft = State(initialValue: model.layout)
    }

    var body: some View {
        List {
            if let message = model.message {
                Banner(problem: message).bareRow()
            }
            Section("Nella Home") {
                ForEach(draft.cards) { card in
                    HStack(spacing: Spacing.medium) {
                        HomeCardLabel(card: card, categories: categories)
                        Spacer(minLength: 0)
                        monthsPicker(card)
                        Button("Togli", systemImage: "minus.circle.fill") {
                            withAnimation(.snappy) { draft.remove(card) }
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .foregroundStyle(Palette.muted)
                        .accessibilityLabel("Togli \(card.title)")
                    }
                }
                .onMove { draft.move(from: $0, to: $1) }
                if draft.cards.isEmpty {
                    Text("Nessuna card: aggiungine una qui sotto.").typeStyle(.caption)
                }
            }
            .designRow()
            Section("Aggiungi") {
                ForEach(draft.addable) { card in
                    Button {
                        withAnimation(.snappy) { draft.add(card) }
                    } label: {
                        HStack(spacing: Spacing.medium) {
                            HomeCardLabel(card: card, categories: categories)
                            Spacer(minLength: 0)
                            Image(systemName: "plus.circle.fill")
                                .foregroundStyle(Palette.accentText)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.borderless)
                }
                Button {
                    pickingCategory = true
                } label: {
                    HStack(spacing: Spacing.medium) {
                        ActionIcon(systemImage: "pin")
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Categoria fissata").typeStyle(.strong)
                                .foregroundStyle(Palette.ink)
                            Text("Una categoria scelta da te").typeStyle(.caption)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(Palette.accentText)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.borderless)
            }
            .designRow()
            if draft != .standard {
                Button("Ripristina la Home di partenza") {
                    withAnimation(.snappy) { draft = .standard }
                }
                .buttonStyle(.ghost(.regular, fullWidth: true))
                .bareRow()
            }
        }
        .designList()
        #if os(iOS)
            .environment(\.editMode, .constant(.active))  // the drag handles, always there
            .navigationBarTitleDisplayMode(.inline)
        #else
            .frame(minWidth: 420, minHeight: 520)
        #endif
        .navigationTitle("Modifica Home")
        .sheet(isPresented: $pickingCategory) {
            NavigationStack {
                CategoryPicker(
                    categories: categories, kind: .expense, selected: nil,
                    title: "Quale categoria?"
                ) { category, _ in
                    if let category { draft.add(.category(category.id)) }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Annulla") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Fatto") {
                    if model.save(draft) { dismiss() }
                }
            }
        }
    }

    /// 6 or 12 months, on the cards that show several.
    @ViewBuilder
    private func monthsPicker(_ card: HomeCard) -> some View {
        if let months = card.months {
            Menu("\(months) mesi") {
                ForEach(HomeCard.monthChoices, id: \.self) { choice in
                    Button("\(choice) mesi") { draft.replace(with: card.showing(months: choice)) }
                }
            }
            .font(AppFont.text(13, weight: .bold, relativeTo: .footnote))
            .fixedSize()
        }
    }
}

/// A card in the editor: its icon, name, and what it says.
private struct HomeCardLabel: View {
    let card: HomeCard
    let categories: CategoriesModel

    private var title: String {
        guard case .category(let id) = card else { return card.title }
        return categories.category(id: id)?.displayName ?? card.title
    }

    var body: some View {
        HStack(spacing: Spacing.medium) {
            ActionIcon(systemImage: card.systemImage)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).typeStyle(.strong).foregroundStyle(Palette.ink)
                Text(card.detail).typeStyle(.caption).foregroundStyle(Palette.muted)
            }
        }
    }
}

extension HomeCard {
    var title: String {
        switch self {
        case .mosaic: "Dove sono andati"
        case .weekReview: "Chiudi la settimana"
        case .shortcuts: "Inbox ed eventi"
        case .trips: "Proposte di viaggio"
        case .whereItWent: "Per categoria"
        case .pace: "Ritmo del mese"
        case .calendar: "Giorno per giorno"
        case .largest: "Spese più grosse"
        case .merchants: "Dove spendi di più"
        case .monthTrend: "Andamento"
        case .incomeAndSpending: "Entrate e uscite"
        case .category: "Categoria fissata"
        }
    }

    var detail: String {
        switch self {
        case .mosaic: "Il mese a riquadri, uno per categoria"
        case .weekReview: "Il rito della settimana"
        case .shortcuts: "Cosa aspetta, e gli eventi in corso"
        case .trips: "Compaiono quando ce n'è una"
        case .whereItWent: "Le categorie in elenco"
        case .pace: "La spesa giorno dopo giorno"
        case .calendar: "Il mese come calendario"
        case .largest: "Le prime cinque del mese"
        case .merchants: "I posti dove va più spesa"
        case .monthTrend: "Il totale mese per mese"
        case .incomeAndSpending: "Mese per mese"
        case .category: "Categoria fissata"
        }
    }

    var systemImage: String {
        switch self {
        case .mosaic: "square.grid.2x2"
        case .weekReview: "checkmark.seal"
        case .shortcuts: "tray"
        case .trips: "airplane"
        case .whereItWent: "chart.bar.xaxis"
        case .pace: "chart.line.uptrend.xyaxis"
        case .calendar: "calendar"
        case .largest: "arrow.up.circle"
        case .merchants: "storefront"
        case .monthTrend: "chart.bar"
        case .incomeAndSpending: "arrow.up.arrow.down"
        case .category: "pin"
        }
    }
}
