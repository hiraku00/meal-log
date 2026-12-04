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

    func save(_ credentials: Credentials) throws {
        let data = try JSONEncoder().encode(credentials)
        SecItemDelete(query as CFDictionary)
        let attributes = query.merging([
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]) { $1 }
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }
}
