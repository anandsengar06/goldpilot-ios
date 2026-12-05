import Foundation
import Security

/// Dashboard keys live only in the iOS Keychain (this device, after first unlock), one item per saved account.
/// They are never written to UserDefaults, files or the app bundle.
enum Keychain {
    private static let service = "GoldPilot.dashboard"
    /// The single key of the first app version (before several accounts existed). Migrated by Accounts.
    static let legacyAccount = "dashboardKey"

    static func keyAccount(_ id: String) -> String { "key-" + id }

    private static func base(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func readKey(account: String = legacyAccount) -> String? {
        var q = base(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data, let s = String(data: data, encoding: .utf8), !s.isEmpty else { return nil }
        return s
    }

    @discardableResult
    static func saveKey(_ key: String, account: String = legacyAccount) -> Bool {
        let data = Data(key.utf8)
        let attrs: [String: Any] = [kSecValueData as String: data,
                                    kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let st = SecItemUpdate(base(account) as CFDictionary, attrs as CFDictionary)
        if st == errSecSuccess { return true }
        if st == errSecItemNotFound {
            var add = base(account)
            add.merge(attrs) { $1 }
            return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
        }
        return false
    }

    static func deleteKey(account: String = legacyAccount) {
        SecItemDelete(base(account) as CFDictionary)
    }
}
