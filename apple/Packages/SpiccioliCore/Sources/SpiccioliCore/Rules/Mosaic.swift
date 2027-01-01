import Foundation

// "Dove sono andati" as tiles: the larger the amount, the larger its tile, and the smallest still
// has room for a symbol and a number.
// - The tiles fill the space in rows, largest first, each row along the shorter side of what is
//   still empty (a treemap). Of all the ways to break them into rows, the one with the squarest
//   tiles wins: they are 7 at most, so 64 ways.
// - No tile gets narrower or lower than the smallest one allowed: it takes the room from its
//   neighbours. When there is no room for all, the smallest amounts go together in the last tile
//   ("Altro").
// Sizes are lengths on screen, so they are Double: money stays a Decimal.

/// A tile of a `Mosaic`: which amounts it stands for, and where it goes.
public struct MosaicTile: Hashable, Sendable {
    /// One amount, or the last ones together ("Altro"): positions in the list of amounts.
    public let amounts: Range<Int>
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    /// Several amounts too small for a tile of their own.
    public var isOthers: Bool { amounts.count > 1 }

    /// How far from a square: 1, or how many times its shorter side the longer one is.
    var stretch: Double { max(width / height, height / width) }
}

/// The space the tiles fill, and how small one may be.
public struct Mosaic: Hashable, Sendable {
    public let width: Double
    public let height: Double
    public let spacing: Double
    public let smallestWidth: Double
    public let smallestHeight: Double
    public let mostTiles: Int

    public init(
        width: Double, height: Double, spacing: Double = 4, smallestWidth: Double,
        smallestHeight: Double, mostTiles: Int = 7
    ) {
        self.width = width
        self.height = height
        self.spacing = spacing
        self.smallestWidth = smallestWidth
        self.smallestHeight = smallestHeight
        self.mostTiles = mostTiles
    }

    /// The tiles of `amounts`, which come largest first. An amount not above zero (a category
    /// whose refunds cover its expenses) has no tile.
    public func tiles(of amounts: [Decimal]) -> [MosaicTile] {
        let sizes = amounts.prefix { $0 > 0 }.map { NSDecimalNumber(decimal: $0).doubleValue }
        guard !sizes.isEmpty, width > 0, height > 0 else { return [] }
        for count in stride(from: min(sizes.count, max(mostTiles, 1)), to: 1, by: -1) {
            let groups = (0..<count).map { $0 == count - 1 ? $0..<sizes.count : $0..<($0 + 1) }
            let items = groups.map { Item(amounts: $0, size: sizes[$0].reduce(0, +)) }
            let space = Space(x: 0, y: 0, width: width, height: height)
            let squarest = arrangements(of: items[...], in: space)
                .filter(keepsTheOrder)
                .map { tiles in (tiles: tiles, stretch: tiles.map(\.stretch).max() ?? 1) }
                .min { $0.stretch < $1.stretch }
            if let squarest, squarest.stretch <= Self.mostStretch || count == 2 {
                return squarest.tiles
            }
        }
        return [MosaicTile(amounts: sizes.indices, x: 0, y: 0, width: width, height: height)]
    }

    /// A tile longer than this many times its other side is a strip: better one tile less.
    private static let mostStretch = 3.5

    /// What a tile stands for, and how much it weighs.
    private struct Item {
        let amounts: Range<Int>
        let size: Double
    }

    /// What is still empty.
    private struct Space {
        var x: Double
        var y: Double
        var width: Double
        var height: Double
    }

    /// Every way to fill `space` with `items` in order where no tile is too small.
    private func arrangements(of items: ArraySlice<Item>, in space: Space) -> [[MosaicTile]] {
        guard !items.isEmpty else { return [[]] }
        return (1...items.count).flatMap { count -> [[MosaicTile]] in
            let after = items.dropFirst(count)
            guard let (row, rest) = fill(space, with: items.prefix(count), before: after) else {
                return []
            }
            return arrangements(of: after, in: rest).map { row + $0 }
        }
    }

    /// One row of tiles, and what it leaves empty for the ones `after` it; nil when some tile would
    /// be too small. A wide space is filled from the left by a column, a tall one from the top.
    private func fill(_ space: Space, with row: ArraySlice<Item>, before after: ArraySlice<Item>)
        -> ([MosaicTile], Space)?
    {
        let isColumn = space.width >= space.height
        let (long, short) = isColumn ? (space.width, space.height) : (space.height, space.width)
        let (smallestDepth, smallestLength) =
            isColumn ? (smallestWidth, smallestHeight) : (smallestHeight, smallestWidth)
        let (size, left) = (row.map(\.size).reduce(0, +), after.map(\.size).reduce(0, +))

        var depth = long
        if !after.isEmpty {
            // Room for the ones that come after, and for these.
            let most = long - spacing - smallestDepth
            guard most >= smallestDepth else { return nil }
            depth = min(max((long - spacing) * size / (size + left), smallestDepth), most)
        }
        let room = short - spacing * Double(row.count - 1)
        guard let lengths = divide(room, by: row.map(\.size), smallest: smallestLength) else {
            return nil
        }

        var tiles: [MosaicTile] = []
        var start = 0.0
        for (item, length) in zip(row, lengths) {
            tiles.append(
                MosaicTile(
                    amounts: item.amounts,
                    x: space.x + (isColumn ? 0 : start), y: space.y + (isColumn ? start : 0),
                    width: isColumn ? depth : length, height: isColumn ? length : depth))
            start += length + spacing
        }
        var rest = space
        if isColumn {
            rest.x += depth + spacing
            rest.width -= depth + spacing
        } else {
            rest.y += depth + spacing
            rest.height -= depth + spacing
        }
        return (tiles, rest)
    }

    /// A larger amount never has a visibly smaller tile: the room given to the smallest ones must
    /// not turn the order around. The gaps alone cost some tiles a little.
    private func keepsTheOrder(_ tiles: [MosaicTile]) -> Bool {
        let areas = tiles.filter { !$0.isOthers }.map { $0.width * $0.height }
        return zip(areas, areas.dropFirst()).allSatisfy { $0 >= $1 * 0.9 }
    }

    /// `length` split in proportion to `sizes`, none below `smallest`; nil when it cannot be.
    private func divide(_ length: Double, by sizes: [Double], smallest: Double) -> [Double]? {
        guard length >= smallest * Double(sizes.count) else { return nil }
        var lengths = [Double?](repeating: nil, count: sizes.count)
        while true {
            let free = lengths.indices.filter { lengths[$0] == nil }
            let room = length - lengths.compactMap(\.self).reduce(0, +)
            let sum = free.map { sizes[$0] }.reduce(0, +)
            let tooSmall = free.filter { room * sizes[$0] / sum < smallest }
            if tooSmall.isEmpty {
                return lengths.indices.map { lengths[$0] ?? room * sizes[$0] / sum }
            }
            for index in tooSmall { lengths[index] = smallest }
        }
    }
}
