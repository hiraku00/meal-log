# Meal Log

食事の記録を iPhone から速く・片手で行うためのネイティブアプリ（SwiftUI）。個人で使うために作っている。

[dashboard](https://github.com/hiraku00/dashboard)（Cloudflare Workers + D1 + R2）の食事記録機能のクライアントで、単体では動かない。記録・写真・解析結果の正本はサーバー側にあり、端末にはキャッシュと送信待ちだけを持つ。

> 状態: 開発中。いまは日ごとの記録の表示、撮影・写真・マイメニュー・履歴と検索からの記録（送れないときは端末に残して送り直す）、確認・修正・確定、複製と削除の取り消し、体重の入力、目標の編集、推移のグラフ、マイメニューの作成、ショートカット（食事を撮る・体重を記録）、今日の残りのウィジェットと撮影のコントロールまで。

## 構成

- 写真を撮って送ると、料理と分量の解析は自分の Mac が後から行う。アプリでは結果を確認・修正して確定する。
- 認証は Cloudflare Access の Service Token（食事の API だけを呼べる専用のもの）。端末では Keychain に保存する。
- 有料の Apple Developer Program は使わない。7日で切れる署名は、Mac の launchd が定期的に再ビルド・再インストールして更新する。

詳しい設計は [docs/DESIGN.md](docs/DESIGN.md)。

## 必要なもの

- Xcode（iOS 26 以降の SDK）と [XcodeGen](https://github.com/yonaskolb/XcodeGen)
- 対応する API を持つサーバー（上記の dashboard）

## 準備と実行

1. `scripts/config.local.sh.example` を `scripts/config.local.sh` に写して、端末の ID・署名チーム・サーバーの URL を入れる。
2. Service Token を Mac のキーチェーンに入れる。`<Client ID>` は自分の値に置き換える（secret は聞かれてから貼る）。

```bash
security add-generic-password -s meal-log:ios-token -a '<Client ID>' -w
```

3. 実機へビルドして入れ、接続情報を送る（`jq` が必要）。

```bash
./scripts/rebuild_and_install.sh --force
```

入るのは、作業フォルダではなく GitHub の `main`。作業中のコードを試しに入れるときは `--local` を付ける。

4. 署名を切らさないために、30分おきの自動再ビルドを登録する。

```bash
sed "s|__PROJECT_DIR__|$PWD|" scripts/launchd/com.hiraku.meallog.rebuild.plist.template > ~/Library/LaunchAgents/com.hiraku.meallog.rebuild.plist
```

```bash
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.hiraku.meallog.rebuild.plist
```

テストは `xcodegen generate` のあと、`xcodebuild test` を実機かシミュレーターを指定して実行する。

## 秘密の扱い

トークン、端末の ID、署名チーム、接続先はリポジトリに置かない。Mac ではキーチェーンと Git 管理外の `scripts/config.local.sh` を使う。

## License

[MIT](LICENSE)
