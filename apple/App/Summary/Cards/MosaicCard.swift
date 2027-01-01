import SpiccioliCore
import SwiftUI

/// Dove sono andati: the month as tiles, each as large as its share and in its category's colour
/// (`Mosaic` lays them out). A tile opens its category; "Altro" and "Tutte" list every one below.
struct MosaicCard: View {
    let model: SummaryModel
    @State private var showingAll = false
    /// The smallest tile still holds a symbol above "107 €", also with large text.
    @ScaledMetric(relativeTo: .headline) private var smallestWidth: CGFloat = 48
    @ScaledMetric(relativeTo: .headline) private var smallestHeight: CGFloat = 52

    private static let height: CGFloat = 300

    var body: some View {
        let shares = model.shares
        if !shares.isEmpty {
            HomeSection(
                title: "Dove sono andati", showingAll: shares.count > 1 ? $showingAll : nil
            ) {
                GeometryReader { proxy in
                    tiles(of: shares, in: proxy.size)
                }
                .frame(height: Self.height)
                if showingAll { SpendingRows(model: model, shares: shares, place: .tilesList) }
            }
        }
    }

    private func tiles(of shares: [SpendingShare], in size: CGSize) -> some View {
        let mosaic = Mosaic(
            width: size.width, height: size.height, smallestWidth: smallestWidth,
            smallestHeight: smallestHeight)
        return ZStack(alignment: .topLeading) {
            ForEach(mosaic.tiles(of: shares.map(\.amount.amount)), id: \.amounts) { tile in
                button(tile, of: shares, corners: corners(of: tile, in: size))
                    .frame(width: tile.width, height: tile.height)
                    .offset(x: tile.x, y: tile.y)
            }
        }
    }

    @ViewBuilder
    private func button(_ tile: MosaicTile, of shares: [SpendingShare], corners: some Shape)
        -> some View
    {
        let held = shares[tile.amounts]
        if tile.isOthers {
            Button {
                withAnimation(.snappy) { showingAll.toggle() }
            } label: {
                MosaicTileLabel(
                    look: CategoryLook(neutral: "ellipsis"), title: "Altro",
                    amount: try! Money(
                        held.map(\.amount.amount).reduce(0, +),
                        currency: held[held.startIndex].amount.currency),
                    corners: corners)
            }
            .buttonStyle(.tile)
        } else {
            let share = held[held.startIndex]
            let route = SpendingRoute(part: share.part, from: .tile)
            NavigationLink(value: route) {
                MosaicTileLabel(
                    look: model.look(of: share.part), title: model.name(of: share.part),
                    amount: share.amount, corners: corners)
            }
            .buttonStyle(.tile)
            .zoomSource(route, radius: Self.innerRadius, outset: 0)
        }
    }

    private static let innerRadius: CGFloat = 8

    /// Rounder at the four corners of the whole mosaic.
    private func corners(of tile: MosaicTile, in size: CGSize) -> some Shape {
        let isLeft = tile.x < 1
        let isTop = tile.y < 1
        let isRight = tile.x + tile.width > size.width - 1
        let isBottom = tile.y + tile.height > size.height - 1
        func radius(_ isOuter: Bool) -> CGFloat { isOuter ? Radius.card : Self.innerRadius }
        return UnevenRoundedRectangle(
            topLeadingRadius: radius(isLeft && isTop),
            bottomLeadingRadius: radius(isLeft && isBottom),
            bottomTrailingRadius: radius(isRight && isBottom),
            topTrailingRadius: radius(isRight && isTop))
    }
}

/// The inside of a tile: the symbol, the name when there is plenty of room for it, and the amount,
/// larger on a larger tile.
private struct MosaicTileLabel<Corners: Shape>: View {
    let look: CategoryLook
    let title: String
    let amount: Money
    let corners: Corners

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let isSmall = side < 72
            VStack(alignment: .leading, spacing: 0) {
                ViewThatFits(in: .horizontal) {
                    if !isSmall {
                        HStack(spacing: 6) {
                            symbol
                            Text(title).typeFont(.strong).lineLimit(1)
                        }
                    }
                    symbol
                }
                Spacer(minLength: 0)
                Text(amount.shown(wholeUnits: true))
                    .font(AppFont.display(Self.textSize(side), relativeTo: .headline))
                    .monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.5)
            }
            .padding(isSmall ? 8 : 12)
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .leading)
        }
        .foregroundStyle(look.symbolColor)
        .background(look.color, in: corners)
        .contentShape(corners)
        .accessibilityElement()
        .accessibilityLabel("\(title), \(spoken)")
    }

    private var symbol: some View {
        Image(systemName: look.symbol).font(.system(size: 15, weight: .semibold))
    }

    private var spoken: String {
        AmountPrivacy.shared.isHidden ? AmountPrivacy.spokenMask : amount.shown()
    }

    /// 14 on the smallest tile, up to 30.
    private static func textSize(_ side: CGFloat) -> CGFloat { min(max(side / 5, 14), 30) }
}

/// A tile dims under the finger.
private struct TileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.snappy(duration: 0.12), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == TileButtonStyle {
    fileprivate static var tile: TileButtonStyle { TileButtonStyle() }
}
