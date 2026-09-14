import Foundation
import Security

/// Generic-password Keychain wrapper. API keys and OAuth tokens never touch
/// UserDefaults, source code, plain files, or logs.
enum KeychainService {
    static let service = "com.bering.aiusagebar"

    @discardableResult
    static func save(_ data: Data, account: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        var attrs = query
        attrs[kSecValueData as String] = data
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(attrs as CFDictionary, nil) == errSecSuccess
    }

    static func read(account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return nil }
        return result as? Data
    }

    @discardableResult
    static func delete(account: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    static func saveString(_ value: String, account: String) -> Bool {
        save(Data(value.utf8), account: account)
    }

    static func readString(account: String) -> String? {
        guard let data = read(account: account) else { return nil }
        guard let value = String(data: data, encoding: .utf8) else { return nil }
        // Self-heal ACL: re-save the item so the running binary becomes its
        // owner. Items created by external tools (e.g. `security` CLI) trigger
        // a Keychain prompt on every read; once re-saved by this app, reads
        // are silent even across rebuilds (one "Always Allow" per new binary).
        save(Data(value.utf8), account: account)
        return value
    }
}
