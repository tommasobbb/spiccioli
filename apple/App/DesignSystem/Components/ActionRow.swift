import SwiftUI

/// The icon of an action or a place to go: its symbol on a tone of its own, so a list of
/// actions is a little colourful without being blue (grey for "Esci", "Elimina" and the like).
struct ActionIcon: View {
    let systemImage: String
    /// Nil: faint grey with an ink symbol.
    var tint: CategoryPastel?

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(tint == nil ? Palette.ink : Palette.onBright)
            .frame(width: 38, height: 38)
            .background(tint?.color ?? Palette.fill, in: .rect(cornerRadius: 12))
    }
}

/// A row of an actions card: icon, title, an optional line under it, and a chevron when it
/// opens something. While `waiting` things wait there, the coin with their number takes the
/// icon's place.
struct ActionRowLabel: View {
    let title: String
    let systemImage: String
    var detail: String?
    var tint: CategoryPastel?
    var titleColor = Palette.ink
    var waiting = 0
    var opensPage = false

    var body: some View {
        HStack(spacing: Spacing.medium) {
            if waiting > 0 {
                CoinCount(waiting, size: 38)
            } else {
                ActionIcon(systemImage: systemImage, tint: tint)
            }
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

/// "Permesso fino al ... 12 marzo 2027": a muted key and its value, under a hairline, inside a
/// card.
struct KeyValueRow<Value: View>: View {
    let key: String
    /// False for the first row of a card that holds only these rows.
    var divider = true
    @ViewBuilder let value: () -> Value

    init(_ key: String, divider: Bool = true, @ViewBuilder value: @escaping () -> Value) {
        self.key = key
        self.divider = divider
        self.value = value
    }

    var body: some View {
        VStack(spacing: 0) {
            if divider { Divider().overlay(Palette.hairline) }
            HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
                Text(key).foregroundStyle(Palette.muted).lineLimit(1)
                Spacer(minLength: Spacing.small)
                value().fontWeight(.semibold).foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.trailing)
            }
            .font(AppFont.text(14, relativeTo: .subheadline))
            .padding(.vertical, 10)
        }
    }
}

extension View {
    /// A row inside a list card: 12 pt above and below (the card gives the 16 pt sides).
    func rowPadding() -> some View {
        padding(.vertical, Spacing.medium)
    }
}

/// Rows stacked with a hairline between them (none above the first or under the last): the
/// inside of a list card whose rows come and go.
struct DividedRows<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        // Group(subviews:) hands over the rows the builder produced, so the hairlines go only
        // between the ones that are really there.
        Group(subviews: content) { rows in
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    if row.id != rows.first?.id { Divider().overlay(Palette.hairline) }
                    row
                }
            }
        }
    }
}
