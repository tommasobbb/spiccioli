import SpiccioliCore
import SwiftUI

/// A bank in a list, in a 44 pt rounded square: the icon of the bank's own app when the app ships
/// one (`BankIcon`, assets `BankIcons/bank-<key>`), else its initial in white on the slab. The
/// icons are bundled, never downloaded: offline they still show, and nobody learns my banks.
struct BankMark: View {
    let name: String
    /// 44 in lists; 32 beside a category badge's small size (Tu's balance card).
    var side: CGFloat = 44

    private var radius: CGFloat { side * 12 / 44 }

    var body: some View {
        if let key = BankIcon.key(for: name) {
            Image("bank-\(key)")
                .resizable()
                .frame(width: side, height: side)
                .clipShape(.rect(cornerRadius: radius))
                .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Palette.hairline))
                .accessibilityHidden(true)
        } else {
            Text(name.first.map { String($0).uppercased() } ?? "?")
                .font(AppFont.display(side * 16 / 44, relativeTo: .headline))
                .foregroundStyle(Palette.onAccent)
                .frame(width: side, height: side)
                .background(Palette.slab, in: .rect(cornerRadius: radius))
                .accessibilityHidden(true)
        }
    }
}
