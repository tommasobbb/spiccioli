import SwiftUI

/// The eye on a cobalt card: hides the amounts of the whole app, or shows them again.
struct HideAmountsButton: View {
    /// Muted on white; white on the hero card's cobalt.
    var color = Palette.muted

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
        .foregroundStyle(color)
        .frame(width: 44, height: 44)
        .contentShape(.rect)
        .buttonStyle(.plain)
    }
}
