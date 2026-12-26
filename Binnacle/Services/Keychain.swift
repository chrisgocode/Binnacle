import Foundation
import Security

/// Small secrets, kept on this device only.
enum Keychain {
    private static func query(_ name: String) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "app.binnacle.dash",
            kSecAttrAccount: name,
        ]
    }

    /// Nil deletes the item.
    static func set(_ value: Data?, _ name: String) {
        SecItemDelete(query(name) as CFDictionary)
        guard let value else { return }
        var item = query(name)
        item[kSecValueData] = value
        item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }

    static func get(_ name: String) -> Data? {
        var search = query(name)
        search[kSecReturnData] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(search as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }
}
