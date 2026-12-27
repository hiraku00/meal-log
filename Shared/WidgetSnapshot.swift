import Foundation
import Security

/// ウィジェットに渡す今日の数字。アプリが今日の記録を取るたびに置く。
/// ウィジェットは通信しない（接続情報を持たせず、本番を叩かない）。
/// 無料の署名では App Group が使えないので、アプリとウィジェットで共有する Keychain のグループに置く。
struct WidgetSnapshot: Codable, Equatable, Sendable {
    /// YYYY-MM-DD（滞在先の日付。MealZone）
    var day: String
    var eaten: Double
    var goal: Double
    var updatedAt: Date

    var remaining: Int { Int((goal - eaten).rounded()) }

    /// Info.plist の SharedKeychainGroup（署名チームの接頭辞が付く）
    private static var query: [CFString: Any]? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "SharedKeychainGroup") as? String else { return nil }
        return [kSecClass: kSecClassGenericPassword, kSecAttrService: "widget", kSecAttrAccount: "today", kSecAttrAccessGroup: group]
    }

    static func load() -> WidgetSnapshot? {
        guard var query else { return nil }
        query[kSecReturnData] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    static func save(_ snapshot: WidgetSnapshot?) {
        guard var query else { return }
        SecItemDelete(query as CFDictionary)
        guard let snapshot, let data = try? JSONEncoder().encode(snapshot) else { return }
        query[kSecValueData] = data
        // ロック画面のウィジェットからも読む
        query[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(query as CFDictionary, nil)
    }
}
