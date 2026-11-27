import SwiftUI

/// The toasts of the whole app: a short "done" line ("Saldo aggiornato: 38,50 €") that slides in
/// at the top and leaves by itself. One at a time: a new one replaces the one on screen. Lives at
/// the root, so a toast shown while a sheet closes appears on the screen underneath.
@MainActor
@Observable
final class ToastCenter {
    struct Item: Equatable {
        let id = UUID()
        let text: String
    }

    private(set) var current: Item?
    private var hiding: Task<Void, Never>?

    func show(_ text: String) {
        let item = Item(text: text)
        current = item
        AccessibilityNotification.Announcement(text).post()
        hiding?.cancel()
        hiding = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.2))
            if !Task.isCancelled, self?.current == item { self?.current = nil }
        }
    }

    func dismiss() {
        hiding?.cancel()
        current = nil
    }
}

/// The toast itself: an ink pill with the happy mascot and the line in bold.
struct Toast: View {
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            Spicciolo(mood: .happy, size: 28).padding(.vertical, -6)
            Text(text)
                .font(AppFont.text(14, weight: .bold, relativeTo: .subheadline))
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Palette.onAccent)
        .padding(.vertical, 10)
        .padding(.horizontal, 14)
        .background(Palette.ink, in: .rect(cornerRadius: 16))
        .shadow(color: Palette.ink.opacity(0.25), radius: 14, y: 8)
    }
}

extension View {
    /// Shows `center`'s toasts over this view, at the top. Put it once, on the root.
    func toastOverlay(_ center: ToastCenter) -> some View {
        overlay(alignment: .top) { ToastHost(center: center) }
    }
}

private struct ToastHost: View {
    let center: ToastCenter

    var body: some View {
        ZStack {
            if let item = center.current {
                Toast(text: item.text)
                    .id(item.id)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .onTapGesture { center.dismiss() }
                    .accessibilityAddTraits(.isStaticText)
            }
        }
        .frame(maxWidth: 480)
        .padding(.horizontal, 14)
        .padding(.top, Spacing.small)
        .animation(.spring(response: 0.35, dampingFraction: 0.75), value: center.current)
    }
}
