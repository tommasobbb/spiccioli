import SwiftUI

/// The iPhone's tab bar: a white pill floating above the screens, with the + in the middle.
/// The system tab bar cannot hold an action button nor take the accent rule, so on the iPhone the
/// app hides it and draws this one. The Mac keeps the system tabs.
struct FloatingTabBar: View {
    @Binding var selection: AppTab
    /// Shown as an orange badge on Inbox, nothing when 0.
    let inboxCount: Int
    let onAdd: () -> Void

    static let height: CGFloat = 66
    /// From the screen's sides and bottom.
    static let margin: CGFloat = 14

    /// How much of the screen the bar covers above a bottom safe area of `safeBottom` points,
    /// with a little air so the last row of a list is not flush with it.
    static func overlap(safeBottom: CGFloat) -> CGFloat {
        max(0, margin + height + Spacing.small - safeBottom)
    }

    var body: some View {
        HStack(spacing: 0) {
            item(.home)
            item(.inbox)
            PlusButton(action: onAdd)
                .offset(y: -18)
                .frame(maxWidth: .infinity)
            item(.movements)
            item(.you)
        }
        .frame(height: Self.height)
        .background(Palette.surface, in: .capsule)
        .softShadow()
        .dynamicTypeSize(...DynamicTypeSize.xLarge)  // the pill keeps its height
    }

    private func item(_ tab: AppTab) -> some View {
        let isActive = selection == tab
        return Button {
            withAnimation(.snappy(duration: 0.2)) { selection = tab }
        } label: {
            VStack(spacing: 2) {
                Image(systemName: tab.systemImage)
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 52, height: 32)
                    .background(isActive ? Palette.accentSoft : .clear, in: .capsule)
                    .overlay(alignment: .topTrailing) {
                        if tab == .inbox && inboxCount > 0 { badge }
                    }
                Text(tab.title)
                    .font(AppFont.text(11, weight: .bold, relativeTo: .caption2))
            }
            .foregroundStyle(isActive ? Palette.accent : Palette.muted)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tab.title)
        .accessibilityValue(tab == .inbox && inboxCount > 0 ? "\(inboxCount) da vedere" : "")
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
    }

    private var badge: some View {
        Text(inboxCount > 99 ? "99+" : "\(inboxCount)")
            .font(AppFont.text(10, weight: .bold, relativeTo: .caption2))
            .monospacedDigit()
            .foregroundStyle(Palette.onAccent)
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 18)
            .background(Palette.attention, in: .capsule)
            .overlay(Capsule().strokeBorder(Palette.surface, lineWidth: 2))
            .offset(x: 4, y: -5)
    }
}

extension EnvironmentValues {
    /// How far the floating tab bar reaches above the bottom safe area (0 on the Mac, and while
    /// the keyboard is up).
    @Entry var floatingTabBarOverlap: CGFloat = 0
}

extension View {
    /// For a tab's screen: hides the system tab bar and keeps the floating one from covering the
    /// last rows (lists scroll under it and stop above it). Nothing on the Mac.
    func floatingTabBarInset() -> some View {
        modifier(FloatingTabBarInset())
    }
}

private struct FloatingTabBarInset: ViewModifier {
    @Environment(\.floatingTabBarOverlap) private var overlap

    func body(content: Content) -> some View {
        #if os(iOS)
            // A margin, not a safe area inset: the system TabView is UIKit underneath, and a
            // SwiftUI inset does not reach the lists inside its tabs. Margins travel in the
            // environment, so they reach every scroll view of the tab, pushed screens too.
            content
                .contentMargins(.bottom, overlap, for: .scrollContent)
                .toolbar(.hidden, for: .tabBar)
        #else
            content
        #endif
    }
}
