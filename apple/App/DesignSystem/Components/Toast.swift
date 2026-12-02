import SwiftUI

/// The toasts of the whole app: a short "done" line ("Saldo aggiornato: 38,50 €") that slides in
/// at the top and leaves by itself. One at a time: a new one replaces the one on screen. Lives at
/// the root, so a toast shown while a sheet closes appears on the screen underneath. Also where
/// the app's few haptics start, so they are played in one place.
@MainActor
@Observable
final class ToastCenter {
    struct Item: Equatable {
        let id = UUID()
        let text: String
        var canUndo = false
    }

    /// What "Annulla" does. Exactly one of the two runs: `expire` when the toast leaves any
    /// other way (time, a tap on it, a newer toast), so what waited for it can go on.
    struct Undo {
        let perform: () -> Void
        var expire: () -> Void = {}
    }

    enum Haptic {
        /// A movement confirmed, classified or deleted, something undone.
        case light
        /// Several things settled at once: "Conferma tutti", the week closed.
        case success
        /// An edit that was not saved.
        case error
    }

    /// A haptic to play: a new id each time, so the same one twice in a row plays twice.
    struct Beat: Equatable {
        let id = UUID()
        let haptic: Haptic
    }

    private(set) var current: Item?
    private(set) var beat: Beat?
    private var undo: Undo?
    private var hiding: Task<Void, Never>?

    func show(_ text: String, undo: Undo? = nil) {
        dismiss()
        let item = Item(text: text, canUndo: undo != nil)
        self.undo = undo
        current = item
        AccessibilityNotification.Announcement(text).post()
        hiding = Task { [weak self] in
            try? await Task.sleep(for: .seconds(item.canUndo ? 5 : 2.2))
            if !Task.isCancelled, self?.current == item { self?.dismiss() }
        }
    }

    func dismiss() {
        hiding?.cancel()
        current = nil
        let expired = undo
        undo = nil
        expired?.expire()
    }

    /// "Annulla": the toast leaves and what it announced is taken back.
    func performUndo() {
        let wanted = undo
        undo = nil
        dismiss()
        guard let wanted else { return }
        play(.light)
        wanted.perform()
    }

    func play(_ haptic: Haptic) {
        beat = Beat(haptic: haptic)
    }
}

/// The toast itself: an ink pill with the happy mascot and the line in bold, and "Annulla" when
/// what it says can be taken back.
struct Toast: View {
    let text: String
    var onUndo: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            Spicciolo(mood: .happy, size: 28).padding(.vertical, -6)
            Text(text)
                .font(AppFont.text(14, weight: .bold, relativeTo: .subheadline))
                .lineLimit(2)
            Spacer(minLength: 0)
            if let onUndo {
                Button("Annulla", action: onUndo)
                    .buttonStyle(.plain)
                    .font(AppFont.text(14, weight: .bold, relativeTo: .subheadline))
                    .underline()
                    .padding(.vertical, 12)  // a finger's height, without a taller pill
                    .contentShape(.rect)
                    .padding(.vertical, -12)
            }
        }
        .foregroundStyle(Palette.onAccent)
        .padding(.vertical, 10)
        .padding(.horizontal, 14)
        .background(Palette.ink, in: .rect(cornerRadius: 16))
        .shadow(color: Palette.ink.opacity(0.25), radius: 14, y: 8)
    }
}

extension View {
    /// Shows `center`'s toasts over this view, at the top: on the root, and on a full screen
    /// cover, which would hide the root's.
    func toastOverlay(_ center: ToastCenter) -> some View {
        overlay(alignment: .top) { ToastHost(center: center) }
    }

    /// Plays `center`'s haptics. Once only, on the root.
    func haptics(_ center: ToastCenter) -> some View {
        sensoryFeedback(trigger: center.beat) { _, beat in
            switch beat?.haptic {
            case .light: .impact(weight: .light)
            case .success: .success
            case .error: .error
            case nil: nil
            }
        }
    }
}

private struct ToastHost: View {
    let center: ToastCenter

    var body: some View {
        ZStack {
            if let item = center.current {
                Toast(text: item.text, onUndo: item.canUndo ? { center.performUndo() } : nil)
                    .id(item.id)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .onTapGesture { center.dismiss() }
            }
        }
        .frame(maxWidth: 480)
        .padding(.horizontal, 14)
        .padding(.top, Spacing.small)
        .animation(.spring(response: 0.35, dampingFraction: 0.75), value: center.current)
    }
}
