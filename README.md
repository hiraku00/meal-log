# Meal Log（iPhone アプリ）

dashboard の食事記録（`/meals`）を、iPhone から速く・片手で記録するためのネイティブアプリ。

- **dashboard の一機能のクライアント**であって、独立したサービスではない。記録・写真・解析結果・目標・体重の正本は dashboard（Cloudflare Workers + D1 + R2）にあり、このアプリはその API を呼ぶ。
- 解析（写真 → 料理・量 → 栄養）は従来どおり Mac の `claude -p`（dashboard の `collector/meals`）が進める。アプリは写真と記録を送り、結果を見て直して確定するだけ。
- 無料の Apple ID（Personal Team）で実機に入れ、7日で切れる provisioning profile は Mac の launchd が自動で再ビルド・再インストールして切らさない（gym-app の Workout Log と同じ方式）。

状態: **設計のみ**。実装はまだ無い。設計書は [docs/DESIGN.md](docs/DESIGN.md)。

## 関係するリポジトリ

| リポジトリ | 役割 |
| --- | --- |
| `~/Practice/dashboard` | 食事記録の正本（API・D1・R2・Web 画面・Mac の解析）。API を変えるときはこちらで PR を出す |
| `~/Practice/gym-app` | 自動再ビルド・再インストールの仕組みの元（`scripts/`） |
| `~/Practice/meal-log`（ここ） | iPhone アプリと、その自動再ビルドのスクリプト |
