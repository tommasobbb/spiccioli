import SwiftUI

// How things move. A page opens from what was touched and goes back into it; a row answers the
// finger; a big number rolls its digits (`HeroAmount`). The system's own motion wherever there is
// one, so "Riduci movimento" and the back swipe keep working.

extension EnvironmentValues {
    /// The stack whose rows and pages are paired (`zoomStack`); nil = plain pushes.
    @Entry fileprivate var zoomNamespace: Namespace.ID?
}

extension View {
    /// On a NavigationStack: lets its pages open from the row that was touched.
    func zoomStack() -> some View { modifier(ZoomStack()) }

    /// What a page opens from: a row, a tile. `id` is the value the link pushes. The page grows
    /// from a rounded rectangle `outset` wider than the row at each side, or its corners would
    /// cut the badge and the amount; a tile, with corners of its own, has 0.
    func zoomSource(
        _ id: some Hashable, radius: CGFloat = Radius.small, outset: CGFloat = Spacing.small
    ) -> some View {
        modifier(ZoomSource(id: id, radius: radius, outset: outset))
    }

    /// The page that opens from the `zoomSource` with the same id. On the Mac, which has no such
    /// transition, it opens as any page.
    func zoomDestination(_ id: some Hashable) -> some View {
        modifier(ZoomDestination(id: id))
    }
}

private struct ZoomStack: ViewModifier {
    @Namespace private var namespace

    func body(content: Content) -> some View {
        content.environment(\.zoomNamespace, namespace)
    }
}

private struct ZoomSource<ID: Hashable>: ViewModifier {
    let id: ID
    let radius: CGFloat
    let outset: CGFloat
    @Environment(\.zoomNamespace) private var namespace

    func body(content: Content) -> some View {
        if let namespace {
            content
                .padding(.horizontal, outset)
                .matchedTransitionSource(id: id, in: namespace) {
                    $0.clipShape(.rect(cornerRadius: radius))
                }
                .padding(.horizontal, -outset)
        } else {
            content
        }
    }
}

private struct ZoomDestination<ID: Hashable>: ViewModifier {
    let id: ID
    @Environment(\.zoomNamespace) private var namespace

    func body(content: Content) -> some View {
        #if os(iOS)
            if let namespace {
                content.navigationTransition(.zoom(sourceID: id, in: namespace))
            } else {
                content
            }
        #else
            content
        #endif
    }
}

/// A row that opens something: it lights up under the finger, as the system's lists do.
struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(.rect)
            .background {
                RoundedRectangle(cornerRadius: Radius.small)
                    .fill(Palette.fill)
                    .padding(.horizontal, -Spacing.small)
                    .opacity(configuration.isPressed ? 1 : 0)
            }
            .animation(
                configuration.isPressed ? nil : .easeOut(duration: 0.25),
                value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == RowButtonStyle {
    /// `.buttonStyle(.row)`
    static var row: RowButtonStyle { RowButtonStyle() }
}
