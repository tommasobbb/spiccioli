import Foundation

/// When the app asks who is holding the phone: at launch, and after a minute or more away. A
/// shorter absence (the bank's page in the browser, another app) does not lock. The moments come
/// from outside, so this knows nothing about the phone.
public struct AppLock: Equatable, Sendable {
    /// How long the app can stay in the background without locking.
    public static let grace: TimeInterval = 60

    public private(set) var isEnabled: Bool
    public private(set) var isLocked: Bool
    /// When the app went to the background; nil while it is in front.
    private var leftAt: Date?

    /// A launch: locked when the lock is on.
    public init(isEnabled: Bool) {
        self.isEnabled = isEnabled
        isLocked = isEnabled
    }

    /// The app went to the background.
    public mutating func left(at now: Date) {
        leftAt = now
    }

    /// The app is leaving the background. A clock moved back counts as a long absence.
    public mutating func returned(at now: Date) {
        guard let leftAt else { return }
        self.leftAt = nil
        let away = now.timeIntervalSince(leftAt)
        if isEnabled, away < 0 || away >= Self.grace { isLocked = true }
    }

    /// The owner was recognised.
    public mutating func unlock() {
        isLocked = false
    }

    /// Turning the lock on does not lock at once: the owner is here. Turning it off unlocks.
    public mutating func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        if !enabled { isLocked = false }
    }
}
