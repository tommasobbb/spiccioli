import SpiccioliCore
import SwiftUI

/// An account's icon, as in Conti: its bank's app icon for an account the bank updates, its
/// type's badge (cash, Satispay, meal vouchers) for one I keep up to date.
struct AccountMark: View {
    let account: Account
    /// The bank's name, when a bank updates it.
    let bank: String?

    var body: some View {
        if account.feed == .bank {
            BankMark(name: bank ?? account.displayName, side: CategoryBadge.Size.medium.side)
        } else {
            CategoryBadge(look: account.type.look, size: .medium)
        }
    }
}
