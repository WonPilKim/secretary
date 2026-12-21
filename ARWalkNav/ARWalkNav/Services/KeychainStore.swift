import Foundation
import Security

/// API 키처럼 민감한 값은 UserDefaults 대신 키체인에 저장한다.
enum KeychainStore {
    private static let service = "ARWalkNav"
    private static let tmapAccount = "tmap-app-key"

    static var tmapAppKey: String? {
        get { read(account: tmapAccount) }
        set {
            if let newValue, !newValue.isEmpty { save(newValue, account: tmapAccount) }
            else { delete(account: tmapAccount) }
        }
    }

    private static func baseQuery(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    private static func read(account: String) -> String? {
        var query = baseQuery(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func save(_ value: String, account: String) {
        delete(account: account)
        var query = baseQuery(account)
        query[kSecValueData as String] = Data(value.utf8)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(query as CFDictionary, nil)
    }

    private static func delete(account: String) {
        SecItemDelete(baseQuery(account) as CFDictionary)
    }
}
