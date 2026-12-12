import Foundation
import Security

struct Credentials: Codable, Equatable, Sendable {
    var baseURL: URL
    var clientId: String
    var clientSecret: String

    /// https のホストと、空でない client id / secret だけを受け付ける
    init?(baseURL: String, clientId: String, clientSecret: String) {
        let trim = { (text: String) in text.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let url = URL(string: trim(baseURL)), url.scheme == "https", url.host() != nil,
              !trim(clientId).isEmpty, !trim(clientSecret).isEmpty else { return nil }
        self.baseURL = url
        self.clientId = trim(clientId)
        self.clientSecret = trim(clientSecret)
    }
}

/// 接続情報は Keychain だけに置く（この端末限り。バックアップで他の端末に移らない）。
struct CredentialStore {
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.hiraku.MealLog.connection",
         kSecAttrAccount as String: "default"]
    }

    func load() -> Credentials? {
        var result: CFTypeRef?
        let search = query.merging([kSecReturnData as String: true]) { $1 }
        guard SecItemCopyMatching(search as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(Credentials.self, from: data)
    }

    /// 上書きする。先に消すと、入れるのに失敗したとき前の接続情報まで無くなるので、消さない
    func save(_ credentials: Credentials) throws {
        let values: [String: Any] = [
            kSecValueData as String: try JSONEncoder().encode(credentials),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(values) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }
}
