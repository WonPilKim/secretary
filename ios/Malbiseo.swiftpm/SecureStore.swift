import Foundation
import Security

/// 로그인 정보는 키체인(암호화 저장소)에 둔다. 이 기기에서만 쓰고 백업으로 다른 기기에 옮기지 않는다.
enum SecureStore {
    private static let service = "com.malbiseo.app"

    static func load(_ key: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    @discardableResult
    static func save(_ data: Data, for key: String) -> Bool {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        let attrs: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let status = SecItemUpdate(base as CFDictionary, attrs as CFDictionary)
        if status == errSecSuccess { return true }
        if status != errSecItemNotFound { SecItemDelete(base as CFDictionary) }
        return SecItemAdd(base.merging(attrs) { $1 } as CFDictionary, nil) == errSecSuccess
    }

    static func delete(_ key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
    }
}

/// 마지막으로 불러온 기록을 폰에 보관해, 인터넷이 끊겨도 바로 보여준다 (계정마다 따로).
struct LocalSnapshot: Codable {
    var name: String
    var memos: [Memo]
    var meetings: [Meeting]
    var schedules: [Schedule]
    /// 예전 버전 파일에는 없어서 선택값
    var goals: [Goal]? = nil
    var goalLogs: [GoalLog]? = nil

    private static func url(_ uid: String) -> URL? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let safe = uid.filter { $0.isLetter || $0.isNumber }
        return dir.appendingPathComponent("records_\(safe).json")
    }

    static func load(uid: String) -> LocalSnapshot? {
        guard let u = url(uid), let data = try? Data(contentsOf: u) else { return nil }
        return try? JSONDecoder().decode(LocalSnapshot.self, from: data)
    }

    func save(uid: String) {
        guard let u = Self.url(uid), let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: u, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func delete(uid: String) {
        guard let u = url(uid) else { return }
        try? FileManager.default.removeItem(at: u)
    }
}
