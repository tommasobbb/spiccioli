#if os(iOS)
    import Foundation
    import LocalAuthentication
    import Observation
    import SpiccioliCore

    /// The app's lock on the iPhone: when it locks is `AppLock`'s rule, here are the owner's
    /// choice (on this device only, UserDefaults) and Face ID, with the phone's passcode when
    /// the face is not recognised.
    @MainActor
    @Observable
    final class AppLockModel {
        private var lock: AppLock
        private let defaults: UserDefaults
        private static let key = "privacy.locksApp"
        private var isAuthenticating = false
        /// Face ID asks by itself once per return: its own prompt makes the app inactive and
        /// active again, and after a refusal it would ask for ever.
        private var hasAsked = false
        /// Why the lock could not be turned on.
        var message: String?

        init(defaults: UserDefaults = .standard) {
            self.defaults = defaults
            lock = AppLock(isEnabled: defaults.bool(forKey: Self.key))
        }

        var isEnabled: Bool { lock.isEnabled }
        var isLocked: Bool { lock.isLocked }

        /// The app went to the background.
        func left() {
            lock.left(at: .now)
            hasAsked = false
        }

        /// The app is leaving the background.
        func returned() {
            lock.returned(at: .now)
        }

        /// The app is in front: asks for the owner if it is locked.
        func askIfLocked() async {
            guard isLocked, !hasAsked else { return }
            await unlock()
        }

        func unlock() async {
            guard !isAuthenticating else { return }
            hasAsked = true
            switch await authenticate(reason: "Apri Spiccioli") {
            // Taking the passcode off the phone needs the passcode: whoever did it is the owner.
            case .recognised, .noPasscode: lock.unlock()
            case .refused: break
            }
        }

        /// Turning the lock on asks at once, so it never locks someone out.
        func setEnabled(_ enabled: Bool) async {
            if enabled {
                guard !isAuthenticating else { return }
                switch await authenticate(reason: "Attiva il blocco") {
                case .recognised: break
                case .refused: return
                case .noPasscode:
                    message = "Per bloccare Spiccioli serve un codice su questo iPhone."
                    return
                }
            }
            lock.setEnabled(enabled)
            defaults.set(enabled, forKey: Self.key)
        }

        private enum Outcome {
            case recognised, refused, noPasscode
        }

        private func authenticate(reason: String) async -> Outcome {
            isAuthenticating = true
            defer { isAuthenticating = false }
            do {
                let recognised = try await LAContext().evaluatePolicy(
                    .deviceOwnerAuthentication, localizedReason: reason)
                return recognised ? .recognised : .refused
            } catch let error as LAError where error.code == .passcodeNotSet {
                return .noPasscode
            } catch {
                return .refused
            }
        }
    }
#endif
