import SwiftUI

/// A filter or a choice, 30 pt high. Wrap it in a Button to make it tappable.
struct Chip: View {
    enum Style: Equatable {
        /// Faint grey: not selected.
        case normal
        /// Ink with white text (inverted on dark): the selected filter.
        case selected
        /// Cobalt-soft: a quiet suggestion.
        case soft
        /// Dashed outline: "add a new one".
        case dashed
        /// The category's own pastel and symbol colour: a category to change ("Ristoranti?").
        case category(CategoryLook)
    }

    let title: String
    var systemImage: String?
    var style = Style.normal

    var body: some View {
        HStack(spacing: 6) {
            if let systemImage { Image(systemName: systemImage).imageScale(.small) }
            Text(title)
        }
        .font(AppFont.text(13, weight: .bold, relativeTo: .subheadline))
        .lineLimit(1)
        .fixedSize()  // never truncated: a row of chips scrolls or wraps instead
        .padding(.horizontal, 11)
        .frame(height: 30)
        .foregroundStyle(foreground)
        .background { background }
        .accessibilityAddTraits(style == .selected ? .isSelected : [])
    }

    private var foreground: Color {
        switch style {
        case .selected: Palette.onSelection
        case .category(let look): look.symbolColor
        case .normal, .soft, .dashed: Palette.ink
        }
    }

    @ViewBuilder private var background: some View {
        switch style {
        case .normal: Capsule().fill(Palette.fill)
        case .selected: Capsule().fill(Palette.selection)
        case .category(let look): Capsule().fill(look.badge)
        case .soft: Capsule().fill(Palette.accentSoft)
        case .dashed:
            Capsule().strokeBorder(Palette.ink, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
        }
    }
}

/// A small status label ("Saldato", "Da vedere"). The tone says what it means, as in the colour
/// rules: positive is lime, attention is tangerine.
struct Pill: View {
    enum Tone {
        /// Lime: done, settled.
        case positive
        /// Tangerine: something waits for you.
        case attention
        /// Cobalt-soft: the app asks or proposes.
        case accent
        /// White: neutral, provisional (on a coloured card).
        case plain
        /// Faint grey: neutral on a white card ("Chiede").
        case neutral
    }

    let title: String
    var tone = Tone.positive

    var body: some View {
        Text(title)
            .font(AppFont.text(12, weight: .bold, relativeTo: .caption))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(textColor)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(color, in: .capsule)
    }

    private var textColor: Color {
        switch tone {
        case .positive, .attention: Palette.onBright
        case .accent, .plain, .neutral: Palette.ink
        }
    }

    private var color: Color {
        switch tone {
        case .positive: Palette.positive
        case .attention: Palette.attention
        case .accent: Palette.accentSoft
        case .plain: Palette.surface
        case .neutral: Palette.fill
        }
    }
}

/// The tangerine dot before something not seen yet ("Da vedere").
struct AttentionDot: View {
    var body: some View {
        Circle().fill(Palette.attention).frame(width: 8, height: 8)
            .accessibilityLabel("Da vedere")
    }
}
