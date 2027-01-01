import Foundation
import Testing

@testable import SpiccioliCore

@Suite("Dove sono andati, as tiles")
struct MosaicTests {
    /// The Home on an iPhone.
    private let mosaic = Mosaic(width: 366, height: 300, smallestWidth: 48, smallestHeight: 48)

    /// Months of very different shapes, largest first.
    static let months: [[Decimal]] = [
        [650, 176, 109, 107, 40, 37, 22, 20, 9, 9],
        [1179],
        [990, 5, 5],
        [5000, 1, 1, 1, 1, 1, 1, 1, 1],
        [100, 100, 100, 100, 100, 100, 100],
        [300, 290, 280, 270, 260, 250, 240, 230, 220, 210, 200],
        [100, 50, 49, 1],
        [812.40, 798.13, 12.5, 9.99, 3, 0.01],
    ]

    private func area(_ tile: MosaicTile) -> Double { tile.width * tile.height }
    private func right(_ tile: MosaicTile) -> Double { tile.x + tile.width }
    private func bottom(_ tile: MosaicTile) -> Double { tile.y + tile.height }
    private func isReadable(_ tile: MosaicTile, from side: Double) -> Bool {
        min(tile.width, tile.height) >= side - 0.001
    }

    @Test func theLargestAmountLeadsAndTheSmallestGoTogether() {
        let tiles = mosaic.tiles(of: Self.months[0])

        #expect(tiles.map(\.amounts) == [0..<1, 1..<2, 2..<3, 3..<4, 4..<5, 5..<6, 6..<10])
        #expect(tiles.map(\.isOthers) == [false, false, false, false, false, false, true])
        // More than half of the money: a full column, more than half as wide.
        #expect(tiles[0].x == 0)
        #expect(tiles[0].height == 300)
        #expect(tiles[0].width > 183)
    }

    @Test func aTileIsAsLargeAsItsShareWhenAllAreReadable() {
        let tiles = Mosaic(
            width: 400, height: 300, spacing: 0, smallestWidth: 1, smallestHeight: 1
        ).tiles(of: [60, 30, 10])

        let percentages = tiles.map { Int((area($0) / 1200).rounded()) }
        #expect(percentages == [60, 30, 10])
    }

    @Test(arguments: months)
    func everyAmountIsInOneTile(_ amounts: [Decimal]) {
        let tiles = mosaic.tiles(of: amounts)

        #expect(tiles.flatMap(\.amounts) == Array(amounts.indices))
        #expect(tiles.count <= 7)
        // Only the last may hold several, and never all of them.
        #expect(tiles.dropLast().allSatisfy { !$0.isOthers })
        #expect(amounts.count == 1 || tiles.count > 1)
    }

    @Test(arguments: months)
    func everyTileIsReadableAndALargerAmountNeverHasASmallerOne(_ amounts: [Decimal]) {
        let tiles = mosaic.tiles(of: amounts)

        #expect(tiles.allSatisfy { isReadable($0, from: 48) })
        let areas = tiles.filter { !$0.isOthers }.map(area)
        for (larger, smaller) in zip(areas, areas.dropFirst()) {
            // The gaps between tiles take a little from some: only almost equal amounts notice.
            #expect(larger >= smaller * 0.9)
        }
    }

    @Test(arguments: months)
    func theTilesFillTheSpaceWithoutOverlapping(_ amounts: [Decimal]) {
        let whole = Mosaic(
            width: 366, height: 300, spacing: 0, smallestWidth: 48, smallestHeight: 48)
        let tiles = whole.tiles(of: amounts)

        let filled = tiles.map(area).reduce(0, +)
        #expect(abs(filled - 109_800) < 0.01)
        for (index, tile) in tiles.enumerated() {
            #expect(tile.x >= 0)
            #expect(tile.y >= 0)
            #expect(right(tile) <= 366.001)
            #expect(bottom(tile) <= 300.001)
            for other in tiles.dropFirst(index + 1) {
                let sideBySide = min(right(tile), right(other)) <= max(tile.x, other.x) + 0.001
                let stacked = min(bottom(tile), bottom(other)) <= max(tile.y, other.y) + 0.001
                #expect(sideBySide || stacked)
            }
        }
    }

    @Test func whatIsNotSpentHasNoTile() {
        #expect(mosaic.tiles(of: []).isEmpty)
        #expect(mosaic.tiles(of: [0, -12]).isEmpty)
        #expect(mosaic.tiles(of: [80, 20, 0, -12]).map(\.amounts) == [0..<1, 1..<2])
    }

    /// Large text on a small phone: fewer tiles, still readable ones.
    @Test func lessRoomMeansFewerTiles() {
        let tiles = Mosaic(width: 284, height: 300, smallestWidth: 90, smallestHeight: 90)
            .tiles(of: Self.months[0])

        #expect(tiles.count < 7)
        #expect(tiles.last?.isOthers == true)
        #expect(tiles.allSatisfy { isReadable($0, from: 90) })
    }

    @Test func aSpaceForOneTileHoldsEverything() {
        let tiles = Mosaic(width: 60, height: 60, smallestWidth: 48, smallestHeight: 48)
            .tiles(of: [3, 2, 1])

        #expect(tiles.map(\.amounts) == [0..<3])
    }
}
