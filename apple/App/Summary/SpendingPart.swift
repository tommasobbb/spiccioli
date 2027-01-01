import SpiccioliCore
import SwiftUI

/// A part of the month's spending: a category, the spending with none (nil), or "Contanti", the
/// withdrawals into cash I don't follow.
enum SpendingPart: Hashable {
    case category(UUID?)
    case cash
}

/// How much of the month a part took.
struct SpendingShare: Identifiable {
    let part: SpendingPart
    let amount: Money
    var id: SpendingPart { part }
}

/// A part to open, and where it was touched: its page grows out of that place, and the same
/// category can be there twice (a tile and a pinned card).
struct SpendingRoute: Hashable {
    enum Place { case tile, tilesList, list, pinned, parentPage }

    let part: SpendingPart
    let from: Place
}

extension SummaryModel {
    /// The month's spending part by part, the largest first.
    var shares: [SpendingShare] {
        let summary = summary
        var shares = summary.expenses.map {
            SpendingShare(part: .category($0.categoryID), amount: $0.amount)
        }
        if summary.cash.amount != 0 {
            shares.append(SpendingShare(part: .cash, amount: summary.cash))
        }
        return shares.sorted { $0.amount.amount > $1.amount.amount }
    }

    func look(of part: SpendingPart) -> CategoryLook {
        switch part {
        case .category(let id): look(of: id)
        case .cash: CategoryLook(.butter, "banknote")
        }
    }

    func name(of part: SpendingPart) -> String {
        switch part {
        case .category(let id): name(of: id)
        case .cash: "Contanti"
        }
    }
}

/// Parts of the month as rows to open.
struct SpendingRows: View {
    let model: SummaryModel
    let shares: [SpendingShare]
    let place: SpendingRoute.Place

    var body: some View {
        VStack(spacing: 0) {
            ForEach(shares) { share in
                let route = SpendingRoute(part: share.part, from: place)
                NavigationLink(value: route) {
                    LegendRow(
                        look: model.look(of: share.part), title: model.name(of: share.part),
                        amount: share.amount)
                }
                .buttonStyle(.row)
                .zoomSource(route)
            }
        }
    }
}
