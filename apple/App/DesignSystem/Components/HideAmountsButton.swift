import SwiftUI

/// The eye: hides the amounts of the whole app, or shows them again. As it is in a screen's bar,
/// where the system dresses it.
struct HideAmountsBarButton: View {
    var body: some View {
        let privacy = AmountPrivacy.shared
        Button(
            privacy.isHidden ? "Mostra importi" : "Nascondi importi",
            systemImage: privacy.isHidden ? "eye.slash" : "eye"
        ) {
            privacy.isHidden.toggle()
        }
    }
}

/// The eye on a page, muted.
struct HideAmountsButton: View {
    var body: some View {
        HideAmountsBarButton()
            .labelStyle(.iconOnly)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(Palette.muted)
            .frame(width: 44, height: 44)
            .contentShape(.rect)
            .buttonStyle(.plain)
    }
}
