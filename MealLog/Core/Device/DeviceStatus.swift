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

    /// 次に再ビルドを試みる日時（前の成功から間隔の日数後）
    var nextRunAt: Date? {
        guard let lastRebuildSuccessAt, let rebuildIntervalDays else { return nil }
        return lastRebuildSuccessAt.addingTimeInterval(Double(rebuildIntervalDays) * 86400)
    }

    var resultLabel: String {
        switch lastRebuildResult {
        case "success": "成功"
        case "source_failed": "コードの取り出しに失敗"
        case "generate_failed": "生成に失敗"
        case "build_failed": "ビルドに失敗"
        case "install_failed": "インストールに失敗"
        case let other: other ?? ""
        }
    }

    static func load(directory: URL = .documentsDirectory) -> RebuildStatus? {
        guard let data = try? Data(contentsOf: directory.appending(path: "meallog_status.json")) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(RebuildStatus.self, from: data)
    }
}

enum DeviceSchedule {
    /// 残りの日数（切り捨て。過ぎていれば0）
    static func days(until date: Date, now: Date = .now) -> Int {
        max(0, Int(date.timeIntervalSince(now) / 86400))
    }

    /// 署名の期限が近いのに入れ直せていないときの知らせ。Mac は残り2日以下で入れ直すので、ふだんは出ない
    static func expiryNotice(expiration: Date?, rebuild: RebuildStatus?, now: Date = .now) -> String? {
        guard let expiration, days(until: expiration, now: now) <= 1 else { return nil }
        let failed = rebuild.flatMap { $0.lastRebuildResult == "success" ? nil : $0.resultLabel } ?? ""
        let reason = failed.isEmpty ? "" : "（Mac の前回の結果: \(failed)）"
        return "\(expiration.formatted(.dateTime.month().day().hour().minute())) にこのアプリが開けなくなります。ロックを解除して Mac につないでください\(reason)"
    }
}
