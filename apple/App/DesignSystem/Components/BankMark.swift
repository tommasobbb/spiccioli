import SwiftUI

/// A bank in a list: its initial in white on the slab, in a 44 pt rounded square. We do not have the
/// banks' colours or logos, so no colour is made up: every bank looks the same but its letter.
struct BankMark: View {
    let name: String

    var body: some View {
        Text(name.first.map { String($0).uppercased() } ?? "?")
            .font(AppFont.display(16, relativeTo: .headline))
            .foregroundStyle(Palette.onAccent)
            .frame(width: 44, height: 44)
            .background(Palette.slab, in: .rect(cornerRadius: 12))
            .accessibilityHidden(true)
    }
}
