import SpiccioliCore
import SwiftUI

/// How a movement to look at appears in the weekly ritual, from plain values (InboxRow reads
/// them from the models): badge, title, then "-68,40 € · Fineco · 26 nov" on the left, which
/// opens it; on the right the category to change ("Spesa?", or "Scegli" when nothing says what
/// it is) and ✓, which confirms it.
struct InboxRowContent: View {
    /// What the chip on the right says.
    enum Guess: Equatable {
        /// What a rule or the bank says it is: "Spesa?", in that category's pastel.
        case suggested(String, CategoryLook)
        /// Nothing says what it is yet: "Scegli".
        case choose
    }

    let look: CategoryLook
    let title: String
    let amount: Money
    /// "Fineco · 26 nov"; empty for none.
    var notes = ""
    var isTransfer = false
    /// The movement the left side opens; nil opens nothing (the design gallery).
    var link: UUID?
    /// Nil hides the chip: no category fits (a transfer, several parts).
    var guess: Guess?
    var onGuess: () -> Void = {}
    let onConfirm: () -> Void

    var body: some View {
        HStack(spacing: Spacing.medium) {
            if let link {
                NavigationLink(value: link) { text }.buttonStyle(.plain)
            } else {
                text
            }
            if let guess {
                Button(action: onGuess) {
                    switch guess {
                    case .suggested(let name, let look):
                        Chip(title: name, systemImage: look.symbol, style: .category(look))
                    case .choose: Chip(title: "Scegli", style: .dashed)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityHint("Cambia categoria")
            }
            Button("Conferma", systemImage: "checkmark", action: onConfirm)
                .buttonStyle(.icon(.small))
        }
        .padding(.vertical, 5)
    }

    private var text: some View {
        HStack(spacing: Spacing.medium) {
            CategoryBadge(look: look)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).typeStyle(.strong).lineLimit(1)
                // The amount first: a long bank name may cut the line, never the amount.
                HStack(spacing: 0) {
                    MoneyText(money: amount, tone: isTransfer ? .plain : .flow)
                        .font(AppFont.text(13, weight: .bold, relativeTo: .caption))
                        .foregroundStyle(isTransfer ? Palette.muted : Palette.ink)
                        .layoutPriority(1)
                    if !notes.isEmpty {
                        Text(" · \(notes)").typeStyle(.caption).lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }
}
