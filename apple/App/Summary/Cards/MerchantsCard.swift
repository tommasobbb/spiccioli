import SpiccioliCore
import SwiftUI

/// A place to open: the movements behind it.
struct SummaryMerchant: Hashable {
    let key: String
}

/// Spese più grosse: the five expenses that cost me the most this month.
struct LargestCard: View {
    let model: SummaryModel

    var body: some View {
        let lines = model.largest(5)
        if !lines.isEmpty {
            SummaryLinesSection(
                title: "Spese più grosse", lines: lines, look: model.look(of:),
                accountName: model.accountName(of:))
        }
    }
}

/// Dove spendi di più: the five places that took the most this month.
struct MerchantsCard: View {
    let model: SummaryModel

    var body: some View {
        let merchants = model.merchants.prefix(5)
        if !merchants.isEmpty {
            HomeSection(title: "Dove spendi di più") {
                DividedRows {
                    ForEach(merchants) { merchant in
                        let route = SummaryMerchant(key: merchant.key)
                        NavigationLink(value: route) { row(merchant) }
                            .buttonStyle(.row)
                            .zoomSource(route)
                    }
                }
            }
        }
    }

    private func row(_ merchant: MerchantTotal) -> some View {
        HStack(spacing: Spacing.medium) {
            VStack(alignment: .leading, spacing: 2) {
                Text(merchant.name).typeStyle(.strong).lineLimit(1)
                Text(merchant.lines.count == 1 ? "1 volta" : "\(merchant.lines.count) volte")
                    .typeStyle(.caption)
            }
            Spacer(minLength: Spacing.small)
            MoneyText(money: merchant.amount).font(AppFont.text(15, weight: .bold))
            Chevron()
        }
        .foregroundStyle(Palette.ink)
        .padding(.vertical, 9)
    }
}

/// The movements of a month in one place, or on one day: the total, then each of them.
struct LinesPage: View {
    let model: SummaryModel
    let title: String
    let caption: String
    let amount: Money
    let lines: [SummaryLine]

    var body: some View {
        FloorScreen(title: title, floor: .month, summary: amount.shown()) {
            VStack(alignment: .leading, spacing: Spacing.small) {
                Text(caption).typeFont(.caption).foregroundStyle(.secondary)
                HeroAmount(money: amount)
            }
        } sheet: {
            if !lines.isEmpty {
                SummaryLinesSection(
                    lines: lines, look: model.look(of:), accountName: model.accountName(of:))
            }
        }
    }
}

/// The movements of the month in one place.
struct MerchantPage: View {
    let model: SummaryModel
    let key: String

    var body: some View {
        // Gone when its last movement changes name while the page is open.
        let merchant = model.merchants.first { $0.key == key }
        LinesPage(
            model: model, title: merchant?.name ?? "Negozio",
            caption: "Speso a \(model.monthNameInText)",
            amount: merchant?.amount ?? .zero(model.summary.totalExpenses.currency),
            lines: merchant?.lines ?? [])
    }
}
