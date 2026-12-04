# meal-log — 作業の前に読むこと

dashboard（`~/Practice/dashboard`）の食事記録（`/meals`）を、iPhone から記録するためのネイティブアプリ。**dashboard の一機能のクライアント**で、データの正本は dashboard の D1 / R2。

## まず読む

1. [docs/DESIGN.md](docs/DESIGN.md) — 設計のすべて。§13 が実装の段階、§14 は決定済み（2026-12-04、すべて推奨どおり）、§15 が実機で確かめること。
2. 下の「進み具合」で、いまどの段階かを確かめる。

## 進み具合

| 段階 | 状態 |
| --- | --- |
| 設計 | 済み（2026-12-04） |
| 0 実機で確かめる（§15） | ほぼ済み（2026-12-04。`BGTaskScheduler` の実行だけ待ち。§15.1） |
| D1 dashboard: アプリ用トークンの権限・`X-Meal-Api` | 済み（2026-12-04。dashboard #344。本番確認済み） |
| D2 dashboard: 冪等キー・状態確認・成分表エクスポート | 済み（2026-12-04。dashboard #346。本番で status・export・304 を確認。二重送信の防止は段階1bで実機確認） |
| 1a 雛形・接続・今日の表示・`scripts/` | 済み（2026-12-04。meal-log #1。LaunchAgent 登録済み。実機でテスト6件・接続の取り込み・取得を確認）。画面の目視は利用者の確認待ち |
| 1b 撮影・送信待ち・再送 | 実装済み（2026-12-04。実機でテスト14件）。撮影〜送信、機内モードからの再送、二重にならないことは実機で未確認 |
| 2 のうちマイメニュー・履歴・検索からの記録 | 実装済み（2026-12-04。1b より前倒しで追加。実機の操作は未確認） |
| 1c 確認・修正・状態確認と通知 | 実装済み（2026-12-04。実機でテスト21件、利用者が操作を確認して問題なし） |
| 追加: 履歴の画像・記録の写真の差し替え | 実装済み（2026-12-04。dashboard #347。実機でテスト22件、利用者が操作を確認して問題なし） |
| 2 の残り（複製・削除の取り消し・ショートカット）と 3（推移・体重・目標・マイメニュー） | 実装済み（2026-12-04。実機でテスト27件、利用者が操作を確認して問題なし）。§5.5 の編集のぶつかり防止は未実装 |
| 4 | 未着手 |

段階を終えたらこの表を更新する。設計から変えたことは DESIGN.md の冒頭に「実装との違い」として書き足す（dashboard の docs と同じ書き方）。

## 2つのリポジトリにまたがる

- アプリ（Swift・`scripts/`）はこのリポジトリ。
- API・D1・認証（`app/lib/access.ts`）の変更は **dashboard リポジトリ**で、そちらのブランチ → PR → CI → マージ → デプロイの流れで行う。dashboard の型（`app/lib/meal-model.ts`・`meal-input.ts`・`meal-nutrients.ts`）と API（`docs/api-reference.md`）が契約の正本。変えたらこちらの DTO と `docs/API.md` も同じ日に直す。
- 自動再ビルドの元は `~/Practice/gym-app/scripts/`（Workout Log）。同じ端末（`DEVICE_ID` は gym-app の `scripts/config.sh` と同じ）を使う。

## 守ること

- 回答・要約・タスク一覧は日本語。
- **このリポジトリは public。** 端末のID・署名チーム・ホスト名・client id・secret・実際の食事や体重のデータ・個人のメールアドレスをコミットしない（環境ごとの値は `scripts/config.local.sh`）。テストの固定データは作り物にする。
- **`devicectl device uninstall` は絶対に使わない**（送信待ちの写真が消える）。アップグレードインストールだけ。
- **本番 D1 を繰り返し叩かない。** 2026-09-21 に確認用のループで 5M reads/日を使い切り、本番が止まった。アプリのポーリング・再送には必ず回数か時間の上限を付ける。本番の確認は1回だけ、先に Cloudflare の使用量を見る。
- client secret はリポジトリ・`config.sh`・ログに書かない（Mac はキーチェーン、iPhone は Keychain）。ホスト名・チーム名・client id も文書に書かない。
- 見本にした他社サービスの名前を、コード・docs・ブランチ名・コミット・PR に書かない。
- 原因や数字は、ログ・コード・実機で確かめてから書く。推測なら推測と書く。
- コミット → push → PR → マージの前に、何を直したかをチャットで説明する。マージまで頼まれたら CI 待ちも含めて終わらせてから報告する。
- 他のセッションと並行で作業するときは、同じチェックアウトを共有せず worktree を使う。
- 画面の確認はシミュレーターで、最後は実機で。実機で確かめていないことは「未確認」と書く。

## ビルド

```bash
xcodegen generate
```

```bash
xcodebuild -project MealLog.xcodeproj -scheme MealLog -destination 'generic/platform=iOS Simulator' -configuration Debug CODE_SIGNING_ALLOWED=NO build
```

（`.xcodeproj` と `Info.plist` は XcodeGen が作る。Git 管理外）

実機で使うときは `scripts/config.local.sh` が要る。テストは実機で走らせる方が速い（シミュレーターは2026-12-04に止まった）。
