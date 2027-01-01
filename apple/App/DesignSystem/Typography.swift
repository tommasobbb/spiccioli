import SwiftUI

/// The two bundled families (App/Resources/Fonts, OFL): Bricolage Grotesque for titles and
/// numbers, DM Sans for text. Both are variable fonts, so one file holds every weight.
/// Sizes follow Dynamic Type: each one grows with the text style it is relative to.
enum AppFont {
    static func display(
        _ size: CGFloat, weight: Font.Weight = .heavy, relativeTo style: Font.TextStyle = .title
    ) -> Font {
        .custom("Bricolage Grotesque", size: size, relativeTo: style).weight(weight)
    }

    /// A typewriter face for text as a machine wrote it (a bank's raw description).
    static func mono(relativeTo style: Font.TextStyle = .caption) -> Font {
        .system(style, design: .monospaced)
    }

    static func text(
        _ size: CGFloat, weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body
    ) -> Font {
        .custom("DM Sans", size: size, relativeTo: style).weight(weight)
    }
}

/// The type scale of the mockups: a role, not a size, so screens stay consistent.
enum TypeStyle: CaseIterable {
    /// A screen's big title, 36/800.
    case title
    /// The title in the bar of a `FloorScreen`, 28/800.
    case floorTitle
    /// A section's title, 20/800.
    case section
    /// A card's title or a question, 18/800.
    case cardTitle
    /// Running text, 15/400.
    case body
    /// The main line of a row, 15/700.
    case strong
    /// Secondary lines, 13/400.
    case caption
    /// Small capitals above a group ("IERI · MAR 25 NOV"), 12/700.
    case label

    var font: Font {
        switch self {
        case .title: AppFont.display(36, relativeTo: .largeTitle)
        case .floorTitle: AppFont.display(28, relativeTo: .title)
        case .section: AppFont.display(20, relativeTo: .title3)
        case .cardTitle: AppFont.display(18, relativeTo: .headline)
        case .body: AppFont.text(15)
        case .strong: AppFont.text(15, weight: .bold)
        case .caption: AppFont.text(13, relativeTo: .caption)
        case .label: AppFont.text(12, weight: .bold, relativeTo: .caption2)
        }
    }

    /// Letter spacing in points: titles are set a little tight, labels a little loose.
    var tracking: CGFloat {
        switch self {
        case .title: -1
        case .floorTitle: -0.7
        case .section: -0.4
        case .cardTitle: -0.2
        case .label: 1
        case .body, .strong, .caption: 0
        }
    }
}

extension View {
    /// Sets a text's role: `Text("Movimenti").typeStyle(.title)`.
    func typeStyle(_ style: TypeStyle) -> some View {
        typeFont(style)
            .foregroundStyle(style == .label || style == .caption ? Palette.muted : Palette.ink)
    }

    /// The role's letters without its colour: on an upper floor the text takes the floor's.
    func typeFont(_ style: TypeStyle) -> some View {
        font(style.font)
            .tracking(style.tracking)
            .textCase(style == .label ? .uppercase : nil)
    }
}
