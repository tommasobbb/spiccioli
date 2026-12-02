import SwiftUI

/// The eye on a cobalt card: hides the amounts of the whole app, or shows them again.
struct HideAmountsButton: View {
    var body: some View {
        let privacy = AmountPrivacy.shared
        Button(
            privacy.isHidden ? "Mostra importi" : "Nascondi importi",
            systemImage: privacy.isHidden ? "eye.slash" : "eye"
        ) {
            privacy.isHidden.toggle()
        }
        .labelStyle(.iconOnly)
        .font(.system(size: 17, weight: .semibold))
        .foregroundStyle(Palette.onAccent)
        .frame(width: 44, height: 44)
        .contentShape(.rect)
        .buttonStyle(.plain)
    }
}
