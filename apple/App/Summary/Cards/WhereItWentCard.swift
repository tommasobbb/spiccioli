import SpiccioliCore
import SwiftUI

/// Per categoria: the month as one bar split by category, and the largest ones to open.
struct WhereItWentCard: View {
    let model: SummaryModel
    /// "Tutte": every category, not only the five largest.
    @State private var showingAll = false

    private static let shownFirst = 5

    var body: some View {
        let shares = model.shares
        if !shares.isEmpty {
            HomeSection(
                title: "Per categoria",
                showingAll: shares.count > Self.shownFirst ? $showingAll : nil
            ) {
                CategoryBar(
                    segments: shares.map {
                        CategorySegment(
                            id: $0.part, color: model.look(of: $0.part).color,
                            value: $0.amount.amount)
                    })
                SpendingRows(
                    model: model,
                    shares: showingAll ? shares : Array(shares.prefix(Self.shownFirst)),
                    place: .list)
            }
        }
    }
}
