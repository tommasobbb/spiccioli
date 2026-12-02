import SpiccioliCore
import SwiftUI

/// Modifica Home: drag the cards to order them, take some off, add others. Nothing changes until
/// "Fatto".
struct HomeEditorView: View {
    let model: HomeLayoutModel
    @State private var draft: HomeLayout
    @Environment(\.dismiss) private var dismiss

    init(model: HomeLayoutModel) {
        self.model = model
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
                        HomeCardLabel(card: card)
                        Spacer(minLength: 0)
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
            if !draft.addable.isEmpty {
                Section("Aggiungi") {
                    ForEach(draft.addable) { card in
                        Button {
                            withAnimation(.snappy) { draft.add(card) }
                        } label: {
                            HStack(spacing: Spacing.medium) {
                                HomeCardLabel(card: card)
                                Spacer(minLength: 0)
                                Image(systemName: "plus.circle.fill")
                                    .foregroundStyle(Palette.accentText)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.borderless)
                    }
                }
                .designRow()
            }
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
}

/// A card in the editor: its icon, name, and what it says.
private struct HomeCardLabel: View {
    let card: HomeCard

    var body: some View {
        HStack(spacing: Spacing.medium) {
            ActionIcon(systemImage: card.systemImage)
            VStack(alignment: .leading, spacing: 1) {
                Text(card.title).typeStyle(.strong).foregroundStyle(Palette.ink)
                Text(card.detail).typeStyle(.caption).foregroundStyle(Palette.muted)
            }
        }
    }
}

extension HomeCard {
    var title: String {
        switch self {
        case .spent: "Speso nel mese"
        case .weekReview: "Chiudi la settimana"
        case .shortcuts: "Inbox ed eventi"
        case .trips: "Proposte di viaggio"
        case .whereItWent: "Dove sono andati"
        }
    }

    var detail: String {
        switch self {
        case .spent: "Totale, entrate e quanto resta"
        case .weekReview: "Il rito della settimana"
        case .shortcuts: "Cosa aspetta, e gli eventi in corso"
        case .trips: "Compaiono quando ce n'è una"
        case .whereItWent: "Il mese diviso per categoria"
        }
    }

    var systemImage: String {
        switch self {
        case .spent: "eurosign"
        case .weekReview: "checkmark.seal"
        case .shortcuts: "tray"
        case .trips: "airplane"
        case .whereItWent: "chart.bar.xaxis"
        }
    }
}
