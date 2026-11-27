import SwiftUI

/// The two heights of the app's buttons.
enum ButtonSize {
    /// 50 pt: a screen's main action.
    case regular
    /// 38 pt: inside cards ("Sì" / "No").
    case small

    var height: CGFloat { self == .regular ? 50 : 38 }
    var font: Font { AppFont.display(self == .regular ? 16 : 14, relativeTo: .headline) }
    var padding: CGFloat { self == .regular ? 20 : 14 }
}

/// Cobalt capsule with white text: the action that moves forward ("Sì", "Salva", "Inizia").
struct PrimaryButtonStyle: ButtonStyle {
    var size = ButtonSize.regular
    var fullWidth = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .capsuleButton(size: size, fullWidth: fullWidth)
            .foregroundStyle(Palette.onAccent)
            .background(Palette.accent, in: .capsule)
            .shadow(
                color: Palette.accent.opacity(size == .regular && isEnabled ? 0.45 : 0),
                radius: 9, y: 8
            )
            .pressable(configuration.isPressed, enabled: isEnabled)
    }
}

/// Faint grey capsule with ink text: the quiet alternative ("No", "Annulla").
struct GhostButtonStyle: ButtonStyle {
    var size = ButtonSize.regular
    var fullWidth = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .capsuleButton(size: size, fullWidth: fullWidth)
            .foregroundStyle(Palette.ink)
            .background(Palette.fill, in: .capsule)
            .pressable(configuration.isPressed, enabled: isEnabled)
    }
}

/// Lime capsule with ink text: the one happy ending ("Torna alla home" when the week is
/// closed). Lime means positive, so it is never an ordinary action.
struct PositiveButtonStyle: ButtonStyle {
    var size = ButtonSize.regular
    var fullWidth = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .capsuleButton(size: size, fullWidth: fullWidth)
            .foregroundStyle(Palette.ink)
            .background(Palette.positive, in: .capsule)
            .shadow(color: Palette.ink.opacity(size == .regular ? 0.25 : 0), radius: 9, y: 8)
            .pressable(configuration.isPressed, enabled: isEnabled)
    }
}

/// A dashed outline, full width: "add another one" at the end of a list ("Nuova categoria").
struct DashedButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .capsuleButton(size: .regular, fullWidth: true)
            .foregroundStyle(Palette.ink)
            .overlay {
                Capsule().strokeBorder(
                    Palette.ink.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            }
            .pressable(configuration.isPressed, enabled: isEnabled)
    }
}

/// A round button around a symbol. Regular: a white 42 pt circle with a small shadow and an
/// ink symbol, a small action next to a title ("Mese prima" ‹ ›). Small: a 34 pt cobalt-soft
/// circle with a cobalt symbol, the action of a list row (✓ in the Inbox). The label is the
/// symbol; give the button a title for VoiceOver.
struct IconButtonStyle: ButtonStyle {
    var size = ButtonSize.regular
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let isSmall = size == .small
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: isSmall ? 14 : 16, weight: .bold))
            .foregroundStyle(isSmall ? Palette.accent : Palette.ink)
            .frame(width: isSmall ? 34 : 42, height: isSmall ? 34 : 42)
            .background(isSmall ? Palette.accentSoft : Palette.surface, in: .circle)
            .shadow(color: Palette.ink.opacity(isSmall ? 0 : 0.1), radius: 2, y: 1)  // smallShadow
            .contentShape(.circle)
            .pressable(configuration.isPressed, enabled: isEnabled)
    }
}

extension ButtonStyle where Self == IconButtonStyle {
    /// `.buttonStyle(.icon)`
    static var icon: IconButtonStyle { IconButtonStyle() }

    /// `.buttonStyle(.icon(.small))`: the cobalt-soft action of a list row.
    static func icon(_ size: ButtonSize) -> IconButtonStyle { IconButtonStyle(size: size) }
}

extension ButtonStyle where Self == DashedButtonStyle {
    /// `.buttonStyle(.dashed)`
    static var dashed: DashedButtonStyle { DashedButtonStyle() }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    /// `.buttonStyle(.primary)`
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }

    static func primary(_ size: ButtonSize, fullWidth: Bool = false) -> PrimaryButtonStyle {
        PrimaryButtonStyle(size: size, fullWidth: fullWidth)
    }
}

extension ButtonStyle where Self == GhostButtonStyle {
    /// `.buttonStyle(.ghost)`
    static var ghost: GhostButtonStyle { GhostButtonStyle() }

    static func ghost(_ size: ButtonSize, fullWidth: Bool = false) -> GhostButtonStyle {
        GhostButtonStyle(size: size, fullWidth: fullWidth)
    }
}

extension ButtonStyle where Self == PositiveButtonStyle {
    static func positive(_ size: ButtonSize, fullWidth: Bool = false) -> PositiveButtonStyle {
        PositiveButtonStyle(size: size, fullWidth: fullWidth)
    }
}

/// The + in the middle of the tab bar: a cobalt circle with the neo-brutal accent.
struct PlusButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(Palette.onAccent)
                .frame(width: 60, height: 60)
                .background(Palette.accent, in: .circle)
                .pop(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Aggiungi spesa")
    }
}

extension View {
    fileprivate func capsuleButton(size: ButtonSize, fullWidth: Bool) -> some View {
        font(size.font)
            .lineLimit(1)
            .padding(.horizontal, size.padding)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .frame(height: size.height)
            .contentShape(.capsule)
    }

    fileprivate func pressable(_ pressed: Bool, enabled: Bool) -> some View {
        scaleEffect(pressed ? 0.97 : 1)
            .opacity(enabled ? 1 : 0.4)
            .animation(.snappy(duration: 0.12), value: pressed)
    }
}
