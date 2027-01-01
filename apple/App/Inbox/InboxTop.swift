import SpiccioliCore
import SwiftUI

// What the Inbox's upper floor shows: one movement, or one question, with its answers.

/// A movement to look at: what it is and how much, then what I answer. The figures open its
/// detail; holding them, as on a row of "Poi", confirms it whatever it is.
struct InboxTopMovement: View {
    let block: MovementBlock
    let categories: CategoriesModel
    let accounts: AccountsModel
    /// "Dopo"; nil when nothing else waits.
    let later: (() -> Void)?
    /// Opens the category picker; nil when no category fits (a transfer, several parts).
    let pickCategory: (() -> Void)?
    let confirm: () -> Void

    private var movement: Movement { block.movement }
    private var route: InboxMovementRoute { InboxMovementRoute(movementID: block.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            NavigationLink(value: route) { figures }
                .buttonStyle(.row)
                .zoomSource(route)
                .contextMenu { InboxMovementMenu(pickCategory: pickCategory, confirm: confirm) }
            if let reason = block.reviewReason {
                Text(reason.explanation(categories: categories)).typeFont(.caption)
            }
            answers
        }
    }

    private var figures: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            HStack(spacing: Spacing.medium) {
                FloorBadge(symbol: categories.look(of: block.splits).symbol, side: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text(movement.displayTitle).typeFont(.cardTitle).lineLimit(2)
                    Text(notes).typeFont(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            HeroAmount(money: movement.amount, signed: true)
            meaning.typeFont(.body)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "Fineco · lun 21 dic · In attesa".
    private var notes: String {
        [
            accounts.account(id: movement.accountID)?.displayName,
            movement.date.startOfDay().formatted(.dateTime.weekday().day().month(.abbreviated)),
            movement.status == .pending ? "In attesa" : nil,
        ]
        .compactMap { $0 }.joined(separator: " · ")
    }

    /// What a rule or the bank says it is: "Categoria: **Ristoranti e bar**".
    private var meaning: Text {
        guard let name = categories.meaning(of: block.splits) else {
            return Text("Senza categoria")
        }
        let bold = Text(name).fontWeight(.bold)
        return isCategorized ? Text("Categoria: \(bold)") : bold
    }

    private var isCategorized: Bool {
        block.splits.count == 1 && block.splits.first?.categoryID != nil
    }

    /// The likely answer is the wide one: "Giusta" when something says what it is, "Scegli"
    /// when nothing does.
    private var answers: some View {
        FloorAnswers(later: later) {
            if let pickCategory {
                if block.splits.first?.kind == nil {
                    Button("Scegli", action: pickCategory)
                        .buttonStyle(.confirm(.regular, fullWidth: true))
                } else {
                    Button("Cambia", action: pickCategory).buttonStyle(.floor)
                    Button(isCategorized ? "Giusta" : "Va bene", action: confirm)
                        .buttonStyle(.confirm(.regular, fullWidth: true))
                }
            } else {
                // How it is split, or which account it went to, is changed in the detail.
                NavigationLink("Apri", value: route).buttonStyle(.floor)
                Button("Va bene", action: confirm)
                    .buttonStyle(.confirm(.regular, fullWidth: true))
            }
        }
    }
}

/// A question with a yes or no: the two movements it is about, and the answers.
struct InboxTopSuggestion: View {
    let words: SuggestionWords
    /// "Dopo"; nil when nothing else waits.
    let later: (() -> Void)?
    let no: () -> Void
    let yes: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            HStack(spacing: Spacing.medium) {
                FloorBadge(symbol: words.look.symbol, side: 46)
                Text(words.question).typeFont(.section)
                    .fixedSize(horizontal: false, vertical: true)
            }
            SuggestionPair(words: words, fill: Palette.onFloor, lineLimit: 2)
            if let explanation = words.explanation {
                Text(explanation).typeFont(.caption).foregroundStyle(.secondary)
            }
            FloorAnswers(later: later) {
                Button("No", action: no).buttonStyle(.floor)
                // Larger: it is the likely answer.
                Button(words.yes, action: yes)
                    .buttonStyle(.confirm(.regular, fullWidth: true))
            }
        }
    }
}

/// The buttons at the bottom of the upper floor: "Dopo" first, always in the same place.
private struct FloorAnswers<Content: View>: View {
    let later: (() -> Void)?
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: Spacing.small) {
            if let later { Button("Dopo", action: later).buttonStyle(.floor) }
            content
        }
        .minimumScaleFactor(0.7)  // three of them in a row, with large text
        .frame(maxWidth: 480)  // on the Mac, not as wide as the window
        .padding(.top, Spacing.tight)
    }
}
