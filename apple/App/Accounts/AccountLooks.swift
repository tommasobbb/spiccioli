import SpiccioliCore
import SwiftUI

extension AccountType {
    /// The badge of an account kept by hand, in the category badge's shape: cash on butter,
    /// meal vouchers on mint, Satispay in its own red (as in the mockup).
    var look: CategoryLook {
        switch self {
        case .cash: CategoryLook(.butter, "banknote")
        case .mealVouchers: CategoryLook(.mint, "creditcard")
        case .satispay:
            CategoryLook(tint: Palette.satispay, symbol: "iphone", symbolColor: Palette.onAccent)
        case .deposit, .savings: CategoryLook(.cobalt, "building.columns")
        case .investments: CategoryLook(.lilac, "chart.line.uptrend.xyaxis")
        case .wallet: CategoryLook(.peach, "wallet.bifold")
        case .current, .card: CategoryLook(.cobalt, "creditcard")
        case .other: CategoryLook(.rose, "tray")
        }
    }
}
