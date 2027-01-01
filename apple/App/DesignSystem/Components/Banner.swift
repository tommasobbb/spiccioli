import SwiftUI

/// How the app talks when something is wrong or went right ("Avvisi e stati"): what happens in
/// bold, then what it means or what to do. One tone per meaning, never alarm red.
struct Banner: View {
    enum Tone {
        /// The slab with white text: no network. Calm, the app keeps working.
        case offline
        /// Lime with the happy mascot: an import that worked.
        case success
        /// Faint tangerine: something the user has to fix (a permission ran out, an edit failed).
        case attention
        /// The card's own colour: a trouble that fixes itself (a bank not answering).
        case calm
    }

    let tone: Tone
    let title: String
    var text: String?
    /// An underlined link after the text ("Rinnova").
    var actionTitle: String?
    var action: (() -> Void)?
    @Environment(\.isOnSheet) private var isOnSheet

    var body: some View {
        HStack(alignment: tone == .success ? .center : .top, spacing: 10) {
            icon
            VStack(alignment: .leading, spacing: Spacing.tight) {
                message
                if let actionTitle, let action {
                    Button(action: action) {
                        Text(actionTitle).typeStyle(.strong).underline()
                    }
                    .buttonStyle(.plain)
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(textColor)
        .padding(.vertical, Spacing.medium)
        .padding(.horizontal, 14)
        .background(fill, in: .rect(cornerRadius: Radius.small))
        .accessibilityElement(children: .combine)
    }

    /// "**Sei offline.** Puoi continuare: …" as one paragraph.
    private var message: some View {
        let bold = Text(title).fontWeight(.bold)
        let line = text.map { Text("\(bold) \($0)") } ?? bold
        return line.font(AppFont.text(14, relativeTo: .subheadline))
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var icon: some View {
        switch tone {
        case .success:
            Spicciolo(mood: .happy, size: 36).padding(.vertical, -6)
        case .offline, .attention, .calm:
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 22)
                .accessibilityHidden(true)
        }
    }

    private var symbol: String {
        switch tone {
        case .offline: "wifi.slash"
        case .attention: "exclamationmark.triangle"
        case .calm, .success: "clock"
        }
    }

    private var textColor: Color {
        switch tone {
        case .offline: Palette.onAccent
        case .success: Palette.onBright
        case .attention, .calm: Palette.ink
        }
    }

    private var fill: Color {
        switch tone {
        case .offline: Palette.slab
        case .success: Palette.positive
        case .attention: Palette.attentionTint
        case .calm: isOnSheet ? Palette.fill : Palette.surface
        }
    }
}

extension Banner {
    /// An error sentence from a model, in the attention tone: the sentence is the whole message.
    init(problem: String) {
        self.init(tone: .attention, title: problem)
    }
}
