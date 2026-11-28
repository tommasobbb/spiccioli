import SwiftUI

extension View {
    /// A pushed screen's title: small and centred in Bricolage 18, between the back button and
    /// the screen's actions. The system toolbar, not a drawn bar: on iOS 26 its buttons are
    /// already round glass buttons like the mockup's, and it keeps swipe-back and the Mac.
    /// `sparkle` adds a small lime sparkle after the title, on a few screens only (Categorie,
    /// Regole): decoration, not a sign of anything.
    func screenTitle(_ title: String, sparkle: Bool = false) -> some View {
        navigationTitle(title)  // the back button's menu and the Mac's window keep the name
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        HStack(spacing: 6) {
                            Text(title)
                            .font(AppFont.display(18, relativeTo: .headline))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                            if sparkle { Doodle.sparkle(size: 14) }
                        }
                    }
                }
            #endif
    }
}
