import SwiftUI

/// Corner radii. Buttons, chips and pills are capsules (fully round ends), so they have none here.
enum Radius {
    /// The sheet of a `FloorScreen`, at its two top corners.
    static let sheet: CGFloat = 30
    /// Cards and sheets.
    static let card: CGFloat = 22
    /// Inputs, banners, inner boxes.
    static let small: CGFloat = 14
}

/// Spacing, in points.
enum Spacing {
    static let tight: CGFloat = 4
    static let small: CGFloat = 8
    static let medium: CGFloat = 12
    /// Between cards, inside a card.
    static let regular: CGFloat = 16
    /// The side margin of a screen.
    static let screen: CGFloat = 18
    static let large: CGFloat = 24
}

extension View {
    /// A small object's shadow (round icon buttons, the segmented control's thumb).
    func smallShadow() -> some View {
        shadow(color: Palette.shadow.opacity(0.1), radius: 2, y: 1)
    }
}
