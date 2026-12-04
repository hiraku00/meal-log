import Foundation

/// 署名の期限（端末の中のプロファイルから読む）と、Mac の再ビルドの記録。
enum ProvisioningInfo {
    static func expirationDate(bundle: Bundle = .main) -> Date? {
        guard let url = bundle.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else { return nil }
        return expirationDate(in: data)
    }

    /// プロファイルは署名の入れ物の中に XML の plist がそのまま入っている
    static func expirationDate(in data: Data) -> Date? {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(from: data[start.lowerBound..<end.upperBound], format: nil) as? [String: Any]
        else { return nil }
        return plist["ExpirationDate"] as? Date
    }
}

struct RebuildStatus: Decodable {
    var lastRebuildAttemptAt: Date?
    var lastRebuildSuccessAt: Date?
    var lastRebuildResult: String?
    var rebuildIntervalDays: Int?

    static func load(directory: URL = .documentsDirectory) -> RebuildStatus? {
        guard let data = try? Data(contentsOf: directory.appending(path: "meallog_status.json")) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(RebuildStatus.self, from: data)
    }
}
