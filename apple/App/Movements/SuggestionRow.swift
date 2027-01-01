import SpiccioliCore
import SwiftUI

/// One suggestion with its question and the two answers. Used in the weekly ritual and in the
/// movement's details; the Inbox puts the same words on its upper floor (`InboxTopSuggestion`).
struct SuggestionRow: View {
    let suggestion: Suggestion
    let model: MovementsModel
    let accounts: AccountsModel

    var body: some View {
        let words = SuggestionWords(suggestion, model: model, accounts: accounts)
        VStack(alignment: .leading, spacing: 10) {
            Text(words.question).typeStyle(.cardTitle)
            SuggestionPair(words: words)
            if let explanation = words.explanation {
                Text(explanation).typeStyle(.caption).foregroundStyle(Palette.muted)
            }
            HStack(spacing: 10) {
                Button("No") { model.dismiss(suggestion) }
                    .buttonStyle(.ghost(.small))
                // Larger: it is the likely answer.
                Button(words.yes, systemImage: "checkmark") { model.accept(suggestion) }
                    .buttonStyle(.confirm(.small, fullWidth: true))
            }
            .padding(.top, 2)
        }
        .padding(.vertical, 2)
    }
}

/// The two movements of a suggestion, each in a light box: where it comes from and its amount,
/// and what is still expected back when it is an advance.
struct SuggestionPair: View {
    let words: SuggestionWords
    var fill = Palette.background
    /// 2 where there is room: a long name then does not hide the day.
    var lineLimit = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(words.pair) { block in
                box(for: block)
            }
        }
    }

    private func box(for block: MovementBlock) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: Spacing.small) {
                Text(words.line(for: block)).lineLimit(lineLimit)
                Spacer(minLength: 0)
                MoneyText(money: block.movement.amount, tone: .flow)
            }
            .font(AppFont.text(13.5, relativeTo: .footnote))
            if let missing = words.stillExpected(in: block) {
                Text("aspetti ancora \(missing.shown())")
                    .typeStyle(.caption)
                    .foregroundStyle(Palette.muted)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, Spacing.small)
        .background(fill, in: .rect(cornerRadius: Radius.small))
    }
}
