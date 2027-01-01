import Foundation
import Security

extension ProviderKey {
    private var item: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.dukeonai.AxisZero.provider",
         kSecAttrAccount as String: rawValue,
         kSecAttrSynchronizable as String: false]
    }

    private var failure: ConnectionFailure {
        ConnectionFailure("Couldn’t access the \(rawValue) key in Keychain. Check your login keychain and try again.")
    }

    func read() throws -> String {
        var query = item
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            throw ConnectionFailure("No saved \(rawValue) key. Enter one to continue.")
        }
        guard status == errSecSuccess, let data = result as? Data,
              let key = String(data: data, encoding: .utf8) else { throw failure }
        return key
    }

    func save(_ key: String) throws {
        let values = [kSecValueData as String: Data(key.utf8)]
        let status = SecItemUpdate(item as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            var newItem = item.merging(values) { _, value in value }
            newItem[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            guard SecItemAdd(newItem as CFDictionary, nil) == errSecSuccess else { throw failure }
        } else if status != errSecSuccess { throw failure }
    }

    func remove() throws {
        let status = SecItemDelete(item as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw failure }
    }
}
