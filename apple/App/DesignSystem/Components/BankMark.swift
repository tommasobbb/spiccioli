import SpiccioliCore
import SwiftUI

/// A bank in a list, in a 44 pt rounded square: the icon of the bank's own app when the app ships
/// one (`BankIcon`, assets `BankIcons/bank-<key>`), else its initial in white on the slab. The
/// icons are bundled, never downloaded: offline they still show, and nobody learns my banks.
struct BankMark: View {
    let name: String

    var body: some View {
        if let key = BankIcon.key(for: name) {
            Image("bank-\(key)")
                .resizable()
                .frame(width: 44, height: 44)
                .clipShape(.rect(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.hairline))
                .accessibilityHidden(true)
        } else {
            Text(name.first.map { String($0).uppercased() } ?? "?")
                .font(AppFont.display(16, relativeTo: .headline))
                .foregroundStyle(Palette.onAccent)
                .frame(width: 44, height: 44)
                .background(Palette.slab, in: .rect(cornerRadius: 12))
                .accessibilityHidden(true)
        }
    }
}
