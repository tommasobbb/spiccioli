import Foundation
import Observation

/// "Nascondi importi": whether amounts are shown as dots, on this device only (UserDefaults).
/// Shared, not in the environment: like the locale, it decides how an amount becomes text, also
/// in the strings built outside a view (toasts, subtitles). A view that shows an amount reads
/// `isHidden` while it draws, so it draws again when it changes.
@MainActor
@Observable
final class AmountPrivacy {
    static let shared = AmountPrivacy()

    /// In the place of the digits: always four, so its width says nothing about the amount.
    static let mask = "••••"

    /// What VoiceOver says instead of reading the dots.
    static let spokenMask = "Importo nascosto"

    private static let key = "privacy.hidesAmounts"
    private let defaults: UserDefaults

    var isHidden: Bool {
        didSet { defaults.set(isHidden, forKey: Self.key) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isHidden = defaults.bool(forKey: Self.key)
    }
}
