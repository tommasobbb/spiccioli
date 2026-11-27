import SwiftUI

/// An accent symbol on cobalt-soft: the icon of an action or a place to go.
struct ActionIcon: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(Palette.accent)
            .frame(width: 38, height: 38)
            .background(Palette.accentSoft, in: .rect(cornerRadius: 12))
    }
}

/// A row of an actions card: icon, title, an optional line under it, and a chevron when it
/// opens something.
struct ActionRowLabel: View {
    let title: String
    let systemImage: String
    var detail: String?
    var titleColor = Palette.ink
    var opensPage = false

    var body: some View {
        HStack(spacing: Spacing.medium) {
            ActionIcon(systemImage: systemImage)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).foregroundStyle(titleColor).typeStyle(.strong)
                if let detail {
                    Text(detail)
                        .font(AppFont.text(12.5, weight: .medium, relativeTo: .caption))
                        .foregroundStyle(Palette.muted)
                }
            }
            Spacer(minLength: 0)
            if opensPage { Chevron() }
        }
        .padding(.vertical, Spacing.medium)
        .contentShape(.rect)
    }
}

/// The › at the end of a row that opens a page; `open` turns it into ⌄ (a tree that is open).
struct Chevron: View {
    var open = false

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Palette.ink)
            .rotationEffect(.degrees(open ? 90 : 0))
            .frame(width: 20)
    }
}

extension View {
    /// A row inside a list card: 12 pt above and below (the card gives the 16 pt sides).
    func rowPadding() -> some View {
        padding(.vertical, Spacing.medium)
    }
}
