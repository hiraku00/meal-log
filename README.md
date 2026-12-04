# Meal Log

食事の記録を iPhone から速く・片手で行うためのネイティブアプリ（SwiftUI）。個人で使うために作っている。

[dashboard](https://github.com/hiraku00/dashboard)（Cloudflare Workers + D1 + R2）の食事記録機能のクライアントで、単体では動かない。記録・写真・解析結果の正本はサーバー側にあり、端末にはキャッシュと送信待ちだけを持つ。

> 状態: 開発中。サーバー側の準備が済み、アプリ本体はこれから。

## 構成

- 写真を撮って送ると、料理と分量の解析は自分の Mac が後から行う。アプリでは結果を確認・修正して確定する。
- 認証は Cloudflare Access の Service Token（食事の API だけを呼べる専用のもの）。端末では Keychain に保存する。
- 有料の Apple Developer Program は使わない。7日で切れる署名は、Mac の launchd が定期的に再ビルド・再インストールして更新する。

詳しい設計は [docs/DESIGN.md](docs/DESIGN.md)。

## 必要なもの

- Xcode（iOS 26 以降の SDK）と [XcodeGen](https://github.com/yonaskolb/XcodeGen)
- 対応する API を持つサーバー（上記の dashboard）

## 秘密の扱い

トークン、端末の ID、署名チーム、接続先はリポジトリに置かない。Mac ではキーチェーンと Git 管理外の `scripts/config.local.sh` を使う。

## License

[MIT](LICENSE)
