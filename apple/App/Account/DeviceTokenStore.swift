import Foundation
import Security
import Synchronization

/// The device token (`make token`), kept in the Keychain and cached in memory: the client reads
/// it before every request, from any thread.
///
/// Keychain item: readable after the first unlock (background refresh works with the phone
/// locked) and only on this device (no iCloud Keychain, no backup restored on another phone).
/// It survives the weekly reinstall of the app.
final class DeviceTokenStore: Sendable {
    struct KeychainError: Error {
        let status: OSStatus
    }

    /// Computed, not stored: `[String: Any]` is not Sendable, so it cannot be a shared constant.
    private static var item: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "dev.spiccioli.app",
            kSecAttrAccount as String: "device-token",
        ]
    }

    private let cached: Mutex<String?>

    init() {
        cached = Mutex(Self.read())
    }

    var current: String? { cached.withLock { $0 } }

    func save(_ token: String) throws(KeychainError) {
        SecItemDelete(Self.item as CFDictionary)
        var attributes = Self.item
        attributes[kSecValueData as String] = Data(token.utf8)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError(status: status) }
        cached.withLock { $0 = token }
    }

    func clear() {
        SecItemDelete(Self.item as CFDictionary)
        cached.withLock { $0 = nil }
    }

    private static func read() -> String? {
        var query = item
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
            let data = result as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
