import Foundation

/// 送信の結果をどう扱うか（DESIGN §7.1）
enum UploadOutcome: Equatable {
    /// 201、または同じ記録が既にある 200
    /// pendingId は、解析を待つ食事（写真の記録）の id
    case sent(day: String, pendingId: String? = nil)
    /// 送り直しても直らない
    case rejected(String)
    /// 接続情報の問題。全部止める
    case unauthorized
    case retry(String)

    /// バックグラウンドの URLSession は転送を止められないので、2xx でも中身が食事の記録かを確かめる
    static func classify(status: Int?, body: Data, redirected: Bool, error: String?) -> UploadOutcome {
        if redirected { return .unauthorized }
        guard error == nil, let status else { return .retry(error ?? "通信できませんでした") }
        let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
        let message = json?["error"] as? String
        switch status {
        case 200, 201:
            guard let id = json?["id"] as? String, let day = json?["day"] as? String else { return .retry("応答を読めませんでした") }
            let state = json?["status"] as? String
            return .sent(day: day, pendingId: state == "pending" || state == "analyzing" ? id : nil)
        case 401, 403: return .unauthorized
        case 400, 413, 415: return .rejected(message ?? "送れない内容です（\(status)）")
        default: return .retry(message ?? "サーバーのエラー（\(status)）")
        }
    }
}

/// 再送の間隔と上限。上限を超えたら自動では送らない（本番を叩き続けない）。
enum RetryPolicy {
    static let maxAttempts = 12
    private static let delays: [TimeInterval] = [30, 120, 600, 1800]

    /// attempts は失敗した回数（1から）。nil なら自動の再送をやめる
    static func delay(afterAttempt attempts: Int) -> TimeInterval? {
        guard attempts < maxAttempts else { return nil }
        return attempts <= delays.count ? delays[max(attempts, 1) - 1] : 3600
    }
}
