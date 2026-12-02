import SwiftUI

#if os(iOS)
    extension View {
        /// Covers the whole app while it is not in front (the app switcher's picture shows no
        /// amounts) and while it is locked. Put it once, on the root. iPhone only: the Mac has
        /// its own lock screen and no app switcher.
        func privacyCover(_ lock: AppLockModel) -> some View {
            modifier(PrivacyCoverModifier(lock: lock))
        }
    }

    private struct PrivacyCoverModifier: ViewModifier {
        let lock: AppLockModel
        @State private var window: PrivacyWindow?
        /// Until the first time in front the launch splash covers the app.
        @State private var hasBeenActive = false
        @Environment(\.scenePhase) private var scenePhase

        func body(content: Content) -> some View {
            content
                .onChange(of: scenePhase, initial: true) { old, new in
                    if new == .background {
                        lock.left()
                    } else if old == .background {
                        lock.returned()  // before the cover goes away
                    }
                    if new == .active { hasBeenActive = true }
                    updateCover()
                    if new == .active { Task { await lock.askIfLocked() } }
                }
                .onChange(of: lock.isLocked) { updateCover() }
        }

        private func updateCover() {
            if window == nil { window = PrivacyWindow(lock: lock) }
            window?.setVisible(lock.isLocked || (hasBeenActive && scenePhase != .active))
            if lock.isLocked { window?.dismissKeyboard() }
        }
    }

    /// The cover's window, above the app's. A SwiftUI overlay would stay under sheets, alerts and
    /// the full-screen ritual; taking the screens away would lose what was open in them.
    @MainActor
    private final class PrivacyWindow {
        private let window: UIWindow
        private var isVisible = false

        /// Nil while the app has no scene yet.
        init?(lock: AppLockModel) {
            let scenes = UIApplication.shared.connectedScenes
            guard let scene = scenes.compactMap({ $0 as? UIWindowScene }).first else { return nil }
            window = UIWindow(windowScene: scene)
            window.windowLevel = .alert + 1
            window.rootViewController = UIHostingController(rootView: PrivacyCover(lock: lock))
            window.accessibilityViewIsModal = true
            window.isHidden = true
        }

        /// The keyboard's window is above every other: it would stay over the locked app.
        func dismissKeyboard() {
            for other in window.windowScene?.windows ?? [] where other != window {
                other.endEditing(true)
            }
        }

        /// At once when it appears (the switcher's picture is taken right after), faded when it
        /// goes.
        func setVisible(_ visible: Bool) {
            guard visible != isVisible else { return }
            isVisible = visible
            if visible {
                window.layer.removeAllAnimations()
                window.alpha = 1
                window.isHidden = false
            } else {
                UIView.animate(withDuration: 0.25) {
                    self.window.alpha = 0
                } completion: { _ in
                    if !self.isVisible { self.window.isHidden = true }
                }
            }
        }
    }

    /// The launch splash's blue and mascot, with "Sblocca" when Face ID did not go through.
    private struct PrivacyCover: View {
        let lock: AppLockModel

        var body: some View {
            LaunchSplash(animatesIn: false)
                .overlay(alignment: .bottom) {
                    if lock.isLocked {
                        Button("Sblocca") { Task { await lock.unlock() } }
                            .font(AppFont.text(16, weight: .bold, relativeTo: .body))
                            .foregroundStyle(Palette.accentText)
                            .padding(.horizontal, 32)
                            .frame(height: 50)
                            .background(Palette.surface, in: .capsule)
                            .buttonStyle(.plain)
                            .padding(.bottom, 40)
                    }
                }
        }
    }
#endif
