# Meal Log（iPhone アプリ）設計書

dashboard の食事記録（`/meals`）を、iPhone のネイティブアプリから記録・確認・確定できるようにする。この文書は、実装に入れる粒度まで決めたもの。

- 状態: 設計（2026-12-04）。前提にした dashboard は `main` の `d4b9708`（#340 まで）。
- dashboard 側の関連文書: `docs/meal-log-design.md`（全体）、`docs/meal-next-design.md`（目標・推移・体重）、`docs/meal-my-menu.md`、`docs/api-reference.md`、`docs/deployment-and-access.md`。
- §14 の決めることは、2026-12-04 にユーザーが**すべて推奨どおり**に決めた。

## 実装との違い

| 項目 | 設計 | 実装 |
| --- | --- | --- |
| §5.4 成分表の版 | 件数と自分の食品の最終更新時刻 | 成分表を書き換えるたびに上がる1行（`meal_food_revision`）。D1 では件数を数えるだけで約2,500行を読むため。版の文字列は `1-<番号>`。wrangler で直接書き換えた場合は上がらない |
| §3.2 再ビルドの間隔 | 前回成功から5日未満なら即終了 | 入れたアプリの署名の残りが2日以下（端数は切り捨て）なら、5日未満でも再ビルドする。期限は入れるのに成功したときに `installed_expiry` へ残す。署名は作り直さずに使い回すことがあり、日数だけでは再ビルドの前に切れた（2026-12-16） |
| §3.2 `config.sh` | `DEVICE_ID` などを直接書く | このリポジトリは公開するので、端末のID・署名チーム・接続先は Git 管理外の `scripts/config.local.sh` に置く（雛形は `config.local.sh.example`） |
| §6.1 日のキャッシュ（段階1a） | SwiftData の `DaySnapshot` | `Caches/Days/<日>.json` に応答をそのまま置く。SwiftData は Outbox を作る段階1bで入れる |
| §8.3 今日の要約（段階1a） | 目標との差、日の左右スワイプ、カレンダー | 段階3で目標との差（kcal・PFC・食物繊維・塩分。1日と食事ごと）と体重の行を追加。日の切り替えは上の矢印（左右スワイプは無い） |
| §8.2・§8.3 記録の入り口 | ＋で記録シート。右下の＋もある | 朝・昼・夜・間食の枠を常に出し、各枠の「記録」から4つ（撮る・写真から・マイメニュー・履歴・検索）を選ぶ。右下の＋は置かない。マイメニュー・履歴は段階2から前倒し |
| §8.6 マイメニュー・履歴 | 別の画面 → 量の調整 → 送る前シート | 1つの画面で、選ぶ・量を直す・時刻と場所を決める。単位があるものは単位ごとに増減する |
| §8.5 確認・修正（段階1c） | 量のドラッグ、単位のチップ、質問への答えのボタン、⋯（写真を1枚残す・複製）、23項目の表 | 量は直接入力・±・倍率。全体を半分にするボタン。質問は表示だけで、量かメモで答える。23項目の表はまだ無い（写真を1枚残す・複製は後で追加） |
| §7.4 解析の通知 | 通知をタップすると確認画面へ | タップで確認待ちの一覧を開く（2026-12-05 から。1件ずつの画面ではない）。状態を聞くのは24時間まで・最大20件 |
| 追加: 履歴の画像と写真の差し替え | 無し | 履歴の品目に画像（差し替えたもの → 無ければ最初に写真付きで記録した写真）。画像をタップして差し替える（過去の記録は変わらない）。写真を付けずに履歴から記録すると、その画像を付ける。記録した食事の写真は、足す・差し替える・消す・1枚だけ残すができる（「保存」「確定」を押すまで反映しない。画面を戻ると変更は捨てる） |
| §6.1・§8.4 場所の候補 | 最近の店を近い順に出す | `recentPlaces` に位置が無いので、近い順にはできない。サーバーが返す順に出す。位置は dashboard のどこでも使われていないので、取らず・送らない（位置の許可も求めない） |
| §8.4 写真の日時 | EXIF → 読み取り許可がある場合のみ PHAsset → いま | EXIF の無い画像（決済の控えなど）があるので、写真を選んだときに読み取りの許可を求める。許可が「選んだ写真のみ」だと読めないことがある |
| §7.1 再送 | 30秒・2分・10分・30分、以降1時間 | 同じ間隔で、失敗12回で自動の再送をやめる（本番を叩き続けないため）。「いま送る」で数え直す |
| §7.1 転送の扱い | リダイレクトは追わない | バックグラウンドの URLSession は必ず追うので、送り先のホストが同じで、応答に記録の `id` と `day` があるときだけ成功にする |
| §8.3 削除の取り消し | 一覧のスワイプで5秒の取り消し | 詳細画面の「消す」も同じ扱い（確認の画面は出さない）。アプリが裏に回ったら、その時点で送る。送る前に終了したら食事は残る |
| §5.5 編集のぶつかり防止 | `baseUpdatedAt` と 409（段階2）。アプリは取り直して差分を見せる | 2026-12-05 に実装。`MealView.updatedAt` を返し、PUT の `baseUpdatedAt` が違えば 409（`code: "stale"`）。アプリは差分は見せず「閉じて読み直す／この内容で上書きする／やめる」を聞く。写真の変更も時刻を進めるので、写真を送る前に状態確認で時刻を確かめ、送った後の時刻を元にして保存する。Web の画面はまだ送らない（後勝ちのまま） |
| §8.7 推移 | グラフの左右スワイプで前の期間 | グラフは指でなぞって値を見るので、期間の移動は期間の行の矢印か横の払い。3か月は90日。日を開くのは、値の欄の「この日を開く」 |
| §14-4 時刻と日の時間帯 | Asia/Bangkok で固定 | 日本に滞在している期間（`Shared/MealZone.swift` の `japanStays`、2026-12-26〜）だけ Asia/Tokyo。dashboard の `app/lib/meal-time.ts` と同じ期間にそろえ、帰る日が決まったら両方の `to` を埋める |
| §8.9 目標 | 段階3まで Web へのリンク | アプリで編集する（今日の要約と設定から）。目安の計算は dashboard の `meal-targets.ts` の写し（画面に出す8項目だけ） |
| §8.6 履歴の食事の種類 | 記録する食事で絞る | 朝・昼・夜・間食・すべてのタブを出す。初めは記録する食事（記録する食事を変えると合わせ直す）。検索語があってもタブで絞る（成分表の候補は絞らない） |
| 追加: マイメニューの作成・編集 | 無し（段階3の項目） | 設定と、記録画面のマイメニューから開く。食材は成分表（自分の食品を含む）の検索だけで、履歴の食材からは足せない。自分の食品の登録は web |
| 段階4 ウィジェットの数字 | 受け渡し方は未定 | 無料の署名では App Group が使えない（プロファイルの中身が空になる）ので、共有の Keychain グループに今日の合計と目標を置く。ウィジェットは通信しない。数字はアプリが今日の記録を取ったときに変わる（Web で記録した分は、アプリを開くまで出ない） |
| 段階4 コントロール | カメラ起動 | コントロールセンター・ロック画面・アクションボタンに置ける「食事を撮る」 |
| 見直し（2026-12-05）撮る入り口 | ＋ボタン → 記録シート → カメラ | タブバーの上（`tabViewBottomAccessory`）に常設の「（時刻から決めた食事）を撮る」。カメラに「このまま送る」があり、送る前の画面を開かずに既定値で送れる（撮る → このまま送る）。「次へ」で従来どおり送る前の画面。撮らずにカメラを閉じたら記録の画面ごと閉じる |
| 見直し 確認待ちの表示 | 要約の上の「確認待ち・解析待ち」の行 | 今日の画面のいちばん上に帯。確認待ち（解析が終わった・失敗した）があればアクセント色、解析中だけなら灰色。一覧の状態の印も、確認待ち・失敗・解析中・確定で記号と色を分ける |
| 見直し 確認・修正 | — | 直したまま戻ろうとすると確認する（戻るボタンを差し替え、端からの払いも止まる）。写真の無い記録にはメモ欄と「解析し直す」を出さない。直した後に解析し直すときは確認する。記録画面の「やめる」も、写真か品目があれば確認する |
| 見直し 写真の縮小・食品検索 | — | 写真の縮小は画面の処理とは別の所で行い、終わるまで「次へ」「このまま送る」は押せない。成分表の名前は取り込むときに一度だけ正規化しておく |
| 見直し 送信待ちの保存先 | 開けなければ作り直さない | 作り直さず（ファイルは残す）、その回だけメモリで動かして今日の画面に帯を出す（起動のたびに落ちるのを避ける）。`OutboxMeal` に項目を足すときは必ず既定値を付ける |
| 見直し（2026-12-05）今日の要約 | 「あと 820 kcal」を大きく | 大きな数字は食べた kcal（web と同じ）、横に「/ 目標」、右に「あと ○」「適量」「+○」を小さく、下にバー。1日・食事ごとの切り替えは右上の小さなメニュー。たんぱく質などは細いバー付き |
| 見直し 今日の画面の並び | — | 知らせ（接続・更新の失敗・アプリの更新など）は1つの帯にまとめ、「もう一度」などのボタンを付ける。記録のある枠は「○○を記録」の行を出さず、見出しの＋から足す。記録が無い日は「まだ記録がありません」 |
| 見直し 確認・修正の画面 | 「保存」「確定」 | 確認待ちでは「あとで」（確認待ちのまま保存）と「確定」。確定済みでは「保存」1つで、確定のまま保存する（`confirm: false` で送ると確認待ちに戻るため）。メモも保存で送る（PUT の `note`）。時刻・場所は1行にたたむ。複製・削除は右上の「⋯」 |
| 見直し 量のシート | 大きな数字・ドラッグ・単位のチップ | 大きな数字を左右になぞると 4pt で 1g。±と倍率のボタンは折り返す並び。キーボードに「閉じる」。単位のチップはまだ無い |
| 見直し 量のシートの単位 | 単位のチップ | 品目が成分表の食品1つで、その食品にマイメニューで単位を付けていれば「1房 120g」「2房 240g」のチップを出す |
| 見直し 画面の地図・データ・構成（§8.2・§6.1・§10.1・§10.2） | メニュータブ、SwiftData の `DaySnapshot`・`FoodEntry`・`StatsSnapshot`、位置の許可 | タブは「今日・推移・設定」の3つ（マイメニューは設定と記録画面から）。SwiftData は送信待ち（`OutboxMeal`）だけで、日の応答は `Caches/Days/*.json`、成分表は `Caches/foods.json`、推移はメモリに10分。位置は取らない（`NSLocationWhenInUseUsageDescription` は無く、代わりに写真の日時を読む `NSPhotoLibraryUsageDescription`）。フォルダ構成は §10.1 より平たい（実物はリポジトリの `MealLog/`） |
| 見直し カメラ・推移・色・通知・体重 | — | カメラは黒地・白いシャッター・フラッシュの切り替え・撮った瞬間の暗転。推移の kcal は目標を1割超えた日を橙に、目標の線は点線。取り直しのあいだは前のグラフを薄く出す。アクセントカラーは青緑（`AccentColor`）。解析の通知をタップすると確認待ちの一覧を開く（§7.4 の差分を解消）。体重のホイールは前回の値の前後 20kg |
| 設計の残り（2026-12-05）23項目の一覧 | 合計をタップで23項目 | 確認・修正の画面の合計をタップするとシートで23項目（主な栄養素・ビタミン・ミネラル・その他）。今日の要約の下にも「23項目を見る」。名前・単位・桁は dashboard の `meal-nutrients.ts` の写し（`Core/Nutrition/NutrientTable.swift`）。ビタミンなどの値が無い品目があるときは、その旨を出す |
| 設計の残り 解析の質問への答え | 「半分だった」などのボタン | 質問ごとに「半分だった」（全品目を半分にする）と「メモで答える」（質問をメモに書き足して、そこへ入力を移す）。答えたあとは「メモを反映して解析し直す」で送る。**2026-12-06 に下の「確かめたいことに、その場で答える」へ置き換えた** |
| 追加（2026-12-06）確かめたいことに、その場で答える | 同上 | 答えをメモに書いてメモ欄まで下りるのは手間で、メモも一覧に長く出ていた。**確認待ちの食事の詳細のいちばん上**で、問いごとに「はい」「いいえ」とひとことの欄（両方使える。「いいえ、豚」）、その下に任意の「ほかに伝えること」（メモの終わりに足す）、「答えて解析し直す」。答えた問いだけ送る。答えはメモとは別に dashboard の `meals.analysis_answers` に持ち（`POST /api/meals/:id` の `answers`。同じ問いは置き換え）、解析には「本人の答え」の節で渡す。解析には**はい・いいえで答えられる問いを1つずつ**書かせる（PROMPT_VERSION 4）。これまでの答えはメモの欄の下に小さく出す。今日の一覧は、品目が無いときもメモを出さず状態を出す。Web のカードも同じ形（見出しのメモ全文をやめた）。「全部を半分にする」は品目の節に残す |
| 追加（2026-12-06）二重に押させない | 写真の「差し替え・消す」はメニュー、解析し直しは確認つき | 写真の下に「差し替え」（撮る・選ぶのメニュー）・「消す」・「これだけ残す」を直接並べる（保存まで反映せず「写真の変更を取り消す」で戻せるので確認しない）。「答えて解析し直す」「メモを反映して解析し直す」も確認を挟まない（写真の変更は先に送る。手で直した品目・時刻・場所は解析の結果に置き換わる）。詳細ではタブと「撮る」を隠し、下の「あとで・確定」と重ならないようにする |
| 設計の残り 今日の画面 | 日の左右の払い・体重の前回差・オフラインの帯 | 要約を左右に払うと前後の日へ（未来へは行かない）。体重の下に「前回（12/3）から −0.3kg」（dashboard の `body.previous`＝その日より前の最後の記録。古い dashboard では出さない）。ネットワークが無いあいだは知らせの帯に「オフライン — 送信待ち N件」 |
| 設計の残り 設定 | 成分表の件数・版・今すぐ更新、トークンの期限 | 「端末の状態」に成分表の件数・版・最後に確かめた時刻と「今すぐ確かめる」（同じ版なら 304 で中身は読まない）。トークンの期限はアプリから分からないので、人が書き留める欄（UserDefaults。14日を切ると赤） |
| 設計の残り 解析の通知 | タップで確認待ちへ | 終わったのが1件なら、通知のタップでその食事を開く（手元に無ければ1回だけ取り直し、無ければ確認待ちの一覧）。2件以上は一覧 |
| 設計の残り カメラの先回りの起動 | 画面を開いたらカメラを温める | しない。カメラを使っている印が出続け、電池も使うため。撮る画面を開いてから起動する（今のまま） |
| 設計の残り Web の保存（§5.5） | 開いた時刻を送る | dashboard の Web のカードも `baseUpdatedAt` を送る。直していないカードは、ほかの画面の変更が来たら新しい内容に揃える（直している途中なら揃えず、保存で 409 を知らせる） |
| 追加（2026-12-13）履歴の場所 | 場所の既定は食事の種類で決まる | 履歴の品目を選んだら、その品目を最後に記録した場所（家・外食、店名、URL）を既定にする。複数選んだときは最初に選んだ履歴の品目。自分で場所を切り替えたら、それを優先する。成分表・マイメニュー・写真だけの記録は、これまでどおり食事の種類で決める |
| 総点検（2027-01-02）§5.5 直している途中の取り直し | 開いたときの `updatedAt` を送る | 詳細は開いたときの内容と時刻を持ち続け、直している途中に取り直しが届いても差し替えない（以前は時刻だけ新しくなり、Web の変更を警告なしで上書きした）。直していなければ新しい内容に揃える。写真だけ先に送れたときは、写真のほかが変わっていなければ時刻を進める |
| 総点検 今日の画面の日付 | — | 今日を見たまま日付が変わったら、前に来たときと、開いたまま日付が変わったときに、新しい今日へ移る。人が選んだ過去の日と、食事の詳細・体重を開いているあいだは動かさない（閉じたときに移る） |
| 総点検 §7.1 再送の時計 | 30秒・2分・… で再送 | アプリを開いているあいだも、いちばん早い再送の時刻に1回だけ起きて送る（以前は、前に来たときなどのきっかけが要った）。12回の上限は同じ |
| 総点検 §7.1 直して送る | 今日の画面の行に「直して送る」「消す」 | 品目（量・消す）・時刻・食事・場所・メモを直せる。写真は変えられない。出すのはサーバーが内容を断ったものだけ（通信の失敗が続いたものは届いていることがあり、直しても同じ `clientRequestId` の前の内容が返って、直した分が消えるため）。1回の品目は30個までで、超えると送る前に止める |
| 総点検（2027-01-02）画面 | — | 確認・修正では「確かめたいこと」を写真より上に出し、「撮る」を隠す（iOS 26.1 以降）。画面を離れて止まった通信は失敗として出さない。記録画面の下のボタンに背景を付け、量の ± を 44pt にする。確認待ちが0件なら案内を出す。マイメニューを直したまま戻るとき・体重を消すときは確認する |
| 総点検 §3.4 送信待ちの写し | バックアップは要らない | 送信待ちだけは端末にしか無いので、Mac へ自動で写す（2026-12-20 から。`scripts/backup_device_data.sh`） |
| 総点検 §3.2 再ビルドの元 | 作業フォルダ | GitHub の `main` だけ（`~/Library/Caches/MealLogRebuild/source` に取り出す。GitHub に届かなければ最後に取った `main`）。作業フォルダを試しに入れるのは `rebuild_and_install.sh --local` を人が実行したときだけ。スクリプト自体は作業フォルダのものが動く |
| 総点検 §3.5 失敗と期限の知らせ | 設定の「端末の状態」だけ | 失敗したら Mac に通知する（24時間に1回まで）。署名の残りが2日を切っても入れ直せていなければ、Mac の通知と今日の画面の帯で知らせる |

---

## 0. 前提（変えないこと）

dashboard の食事記録の前提をそのまま引き継ぐ。

| 前提 | 内容 |
| --- | --- |
| 正本は dashboard | 記録・写真・品目・目標・体重は D1 / R2 にだけ正本を持つ。アプリの端末内データはキャッシュと送信待ちだけ |
| 費用0円 | 有料 API・有料の Apple Developer Program は使わない。解析は Mac の `claude -p` |
| 栄養値はコードで計算 | AI には「何が何g」までを言わせ、数値は成分表から `per100 × g` で出す。アプリも同じ式で計算する（サーバーが保存時に計算し直す） |
| タイ中心・日付の境目は Asia/Bangkok | 「その日」の判定は端末のタイムゾーンではなく Asia/Bangkok（dashboard の `todoDate()` と同じ） |
| 夜は家・昼は外食 | 食事の種類と場所の既定値は dashboard の `defaultMealType()` / `defaultPlaceKind()` と同じ規則 |
| D1 の読み取りを抑える | Free プランの 5M reads/日。2026-09-21 にループで使い切って本番が止まった前例がある。アプリはポーリングで D1 を叩き続けない（§7.5） |
| Workers の CPU | Free の 10ms を常に少し超えて動いている。アプリのために Worker に重い処理（画像の縮小など）を足さない。縮小は端末でやる |

---

## 1. 目的と、いまの Web 画面の問題

### 1.1 目的

1. **撮ってから送るまでを2タップ・5秒以内**にする（昼の外食で、食べる前にさっと撮れる）。
2. **確認・修正・確定を片手で**できるようにする（g の直しが一番多い操作）。
3. 電波が悪い・Mac が寝ている、でも**記録が抜けない**（送信待ちを端末に持ち、後で送る）。
4. 無料 Apple ID の **7日の期限で使えなくならない**（自動再ビルド）。

### 1.2 Web 画面（スマホのブラウザ）で困ること → アプリでの解き方

| Web での問題 | 原因 | アプリでの解き方 |
| --- | --- | --- |
| 撮るまでが遠い | ブラウザ → ブックマーク → Access のログイン → ページ読み込み → 「写真を追加」→ ファイル選択 | ホームの「＋」1タップでカメラが開く。App Shortcuts（「食事を撮る」）でアクションボタン・Siri からも |
| ログインが切れる | Access のセッション期限 | Service Token を Keychain に持つので、ログイン画面が出ない |
| 通信が悪いと失敗する | フォーム送信が一発勝負 | 送信待ち（Outbox）に入れてすぐ閉じる。バックグラウンドで再送 |
| g の数字入力がつらい | 小さい input とキーボード | 大きな数字＋「−10 / +10」「半分・1人前・大盛り」ボタン、ドラッグで増減 |
| 画面が縦に長く、目的の操作まで遠い | Web は1ページに全部を並べている | タブとシートに分け、操作は画面下半分（親指の届く範囲）に寄せる |
| 食品検索が遅い | 1文字ごとに `GET /api/meals/foods?q=`（D1 の LIKE。全件走査で1回 約2,500 reads） | 成分表を端末に一度だけ取り込み、端末内で即時検索（§6.3）。D1 読み取りも減る |
| 解析が終わったか分からない | 開き直すまで分からない | 解析待ちがある間だけ軽い状態確認＋ローカル通知「確認待ちが2件あります」（§7.4） |

---

## 2. 全体構成

```text
┌────────────── iPhone（Meal Log） ──────────────┐
│ SwiftUI 画面                                    │
│   │                                             │
│ AppModel（@Observable） ─ DayCache / FoodCatalog │ ← SwiftData（キャッシュ）
│   │                       ImageCache（ファイル） │
│ APIClient ── Outbox（送信待ち。SwiftData＋写真ファイル）
│   │           └ バックグラウンド URLSession で multipart をアップロード
│   │  ヘッダー: CF-Access-Client-Id / CF-Access-Client-Secret（Keychain）
└───┼─────────────────────────────────────────────┘
    ▼ HTTPS
Cloudflare Access（Service Auth: meal-log-ios トークン）
    ▼  JWT（common_name = アプリ用 client id）
dashboard Worker（vinext）  /api/meals/*  ── D1（meals ほか）・R2（写真）
    ▲
    │ Service Token（collector 用。従来どおり）
Mac: collector/meals（launchd 5分ごと, claude -p で解析）

Mac: meal-log/scripts（launchd 30分ごと）
    ├ 5日おきに xcodebuild → devicectl install（期限切れ防止）
    └ 端末へ接続情報・状態 JSON を devicectl copy to
```

### 2.1 dashboard との役割分担

| 機能 | dashboard（Worker・Web） | Meal Log（iPhone） | Mac |
| --- | --- | --- | --- |
| 記録の保存・写真保存 | ◯（正本） | 送るだけ | |
| 解析 | 解析待ちを渡す・結果を受ける | | ◯（`claude -p`） |
| 確認・修正・確定 | ◯（Web 画面も残す） | ◯（主な入口） | |
| 目標・推移・体重 | ◯（計算・保存） | 表示・入力 | |
| マイメニュー・自分の食品の作成 | ◯ | 段階3で（それまでは Web） | |
| 成分表の取り込み | ◯ | 端末に読み取り専用コピー | ◯（取り込み元） |
| アプリの再ビルド | | | ◯（このリポジトリの `scripts/`） |

**Web 画面は消さない。** 細かい設定（目標の詳細、自分の食品の作成、地図リンクの解決）は当面 Web のまま。アプリは「毎日使う操作」に絞る。

### 2.2 API の契約の持ち方

- アプリが使う API の形は、dashboard の `app/lib/meal-model.ts` の型（`MealsModel`・`MealView` など）が正本。アプリ側は `MealLog/Core/API/DTO/` に Codable で写す。
- dashboard 側で食事 API を変えるときは、このリポジトリの [API.md](API.md)（段階1で作る。§5 の内容を移す）と DTO も同じ日に直す。
- 互換性の検知: dashboard の `/api/meals/*` の応答ヘッダーに `X-Meal-Api: 1` を付け（§5.6）、アプリは自分の対応版より新しい版を受けたら設定画面に「アプリの更新が必要」と出す（再ビルドで直る）。

---

## 3. 無料 Apple ID での配布と期限切れ対策

gym-app（Workout Log）の `scripts/` の方式をそのまま使う。違いは「端末のデータが正本ではない」ので、バックアップ・復元の仕組みが要らない点。

### 3.1 無料 Apple ID（Personal Team）の制約

| 制約 | 影響 | 対応 |
| --- | --- | --- |
| provisioning profile が7日で切れる | 切れるとアプリが起動しない（データは消えない） | 5日おきに自動で再ビルド・再インストール（§3.2） |
| 端末に入れられる無料署名アプリの数・週ごとの App ID 数に上限がある | Workout Log と Meal Log で2つ。拡張（ウィジェット等）は別の App ID が要る | 段階1〜3は拡張を作らない。ウィジェットは段階4で、上限を実機で確かめてから（§15） |
| Push 通知の capability が使えない | サーバーから「解析が終わった」を送れない | アプリが状態を見に行き、ローカル通知を出す（§7.4） |
| iCloud / CloudKit が使えない | 端末間同期は無し | 正本は dashboard なので不要 |

### 3.2 自動再ビルド（gym-app からの差分）

`scripts/` に gym-app と同じ形で置く。

| ファイル | 内容 | gym-app からの差分 |
| --- | --- | --- |
| `config.sh` | `PROJECT_DIR`・`BUNDLE_ID=com.hiraku.MealLog`・`DEVICE_ID`（gym-app と同じ端末）・`LOG_DIR=~/Library/Logs/MealLogRebuild` | バックアップ先は無い |
| `lib_status.sh` | `device_reachable`（`devicectl device info details` の `Device State`）・`update_and_push_status`・`prune_old_logs` | 状態 JSON の転送先が `Documents/meallog_status.json` |
| `rebuild_and_install.sh` | 30分おき起動 → 前回成功から5日未満なら即終了 → 端末に届けば profile の残りを見て（2日以下なら作り直し）`xcodebuild` → `devicectl device install app` → 状態 JSON と接続情報を送る | バックアップの取得・復元ファイルの送り込みは無い。代わりに `push_connection.sh` を呼ぶ。**端末ごとのロック**（§3.3） |
| `push_connection.sh` | Mac のキーチェーンにある接続情報を端末へ送る（§4.3） | 新規 |
| LaunchAgent | `com.hiraku.meallog.rebuild.plist`（`StartInterval` 1800） | リポジトリ外（`~/Library/LaunchAgents/`）。雛形を `scripts/launchd/` に置く |

守ること（gym-app と同じ）:

- **`devicectl device uninstall` を絶対に使わない。** アップグレードインストールだけ。アンインストールは送信待ち（まだ送っていない写真）を消す。
- `DerivedData` のパスは `xcodebuild -showBuildSettings` から求める（gym-app は固定パスで書いているが、ハッシュ部分が環境で変わるため）。
- ログは14日で消す。

### 3.3 2つのアプリの再ビルドがぶつからないように

Workout Log と Meal Log の再ビルドは、どちらも30分おきに同じ端末を見に行く。同時に `xcodebuild`・`devicectl install` が走ると遅く、失敗の原因が追いにくい。

- 両方のスクリプトが同じロック `~/Library/Caches/ios-device-rebuild.lock`（`mkdir` で取るロック。60分より古いロックは壊れたものとして消す）を取ってから端末に触る。取れなければ「他のアプリが再ビルド中」とログに書いて終了（30分後にまた来る）。
- gym-app 側にも同じ数行を足す（gym-app の小さな PR）。足すまでの間も、Meal Log 側のロックだけで実害は小さい。

### 3.4 端末のデータが消えた場合

- 端末にあるのは「キャッシュ」と「送信待ち」だけ。キャッシュは dashboard から取り直せる。
- 送信待ちの写真は、アプリ内カメラで撮ったものを**写真ライブラリにも保存する**（設定で切り替え。既定はオン）。端末のアプリデータが消えても、写真アプリから選び直せば記録し直せる。
- したがって gym-app の `daily_backup.sh`・復元ファイル・削除済みID（tombstone）は作らない。

### 3.5 アプリ内の「端末の状態」

設定 → 「端末の状態」で次を出す（gym-app の `SyncStatusView` と `DeviceSyncStatus` を移植）。

- 署名の期限（端末の `embedded.mobileprovision` から読む。Mac 不要）。残り2日以下で赤。
- 最終再ビルド・結果・次回予定（Mac が送る `Documents/meallog_status.json`）。
- 送信待ちの件数と、いちばん古いものの経過時間。
- dashboard への接続（最後に成功した時刻、最後のエラー）。
- API の版（`X-Meal-Api`）。

---

## 4. 認証

### 4.1 方式: アプリ専用の Service Token

dashboard は Cloudflare Access に守られている（ホスト全体）。アプリからの呼び方は Service Token を推奨する。

| 方式 | 良い点 | 悪い点 | 判断 |
| --- | --- | --- | --- |
| **アプリ専用の Service Token** | ログイン画面が無い。バックグラウンド送信でも切れない | 端末が盗まれると使われうる（→ 権限を食事 API に絞る・失効できる） | **採用** |
| Access のログインを WebView で通して Cookie を使う | 人のログインと同じ | セッション期限で切れる。バックグラウンド送信と相性が悪い。実装が重い | 不採用 |
| collector の Service Token を流用 | 設定が要らない | 解析結果の書き込みなど機械専用の API まで呼べてしまう | **不可** |

### 4.2 dashboard 側で権限を絞る

いまの `requireServiceToken()`（`app/lib/access.ts`）は、**どの** Service Token でも機械専用 API（`/api/meals/pending`・`/api/meals/:id/analysis`・`/api/meals/foods` の POST・日報の取り込みなど）を通す。アプリ用トークンを足すと、アプリからもそれらが呼べてしまうので、次を足す（§5.1 の PR）。

1. Worker の secret `ACCESS_APP_CLIENT_IDS`（カンマ区切り。アプリ用トークンの client id）。
2. `guardRequest()`: 検証した JWT の `common_name` がアプリ用なら、**許可するパスを `/api/meals` 以下だけに限る**（それ以外は 403）。
3. `requireServiceToken()`: `common_name` がアプリ用なら 403（機械専用 API はアプリから呼べない）。
4. secret が無いときは今と同じ動き（ローカル開発・テストを壊さない）。`wrangler.jsonc` の `vars` には書かない（Access の2つの値と同じ理由）。

Cloudflare 側でユーザーがやること（ダッシュボード操作）:

- Zero Trust → Service Tokens で `meal-log-ios` を作る（期限は1年を推奨。期限は設定画面の「接続」に手で書いておく）。
- Access Application の Service Auth ポリシーに `meal-log-ios` を足す。

### 4.3 トークンを端末に入れる

長い secret を iPhone で打たないで済むようにする。

1. ユーザーが Mac のキーチェーンに `meal-log:ios-token`（アカウント名 = client id、パスワード = secret）を入れる（コマンドは README に書く）。
2. `push_connection.sh` がキーチェーンから読み、`{ baseURL, clientId, clientSecret }` の JSON を一時ファイルにして `devicectl device copy to` で `Documents/meallog_connection.json` へ送る。一時ファイルはすぐ消す。
3. アプリは起動時にそのファイルを見つけたら、iOS の Keychain（`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`）へ入れ、**ファイルを消す**。
4. `UIFileSharingEnabled` / `LSSupportsOpeningDocumentsInPlace` は付けない（ファイルアプリから Documents が見えないように）。
5. 予備: 設定 → 接続 で、client id / secret を貼り付けても入れられる。

再発行したとき: Mac のキーチェーンを直して `push_connection.sh` を1回流す（再ビルドを待たなくてよい）。

---

## 5. dashboard 側に要る変更

dashboard リポジトリで PR を出す。アプリの段階1の前に 5.1〜5.4 が要る。

### 5.1 アプリ用トークンの権限（§4.2）

- `app/lib/access.ts`: `readAppClientIds(env)`・`guardRequest()` にパスの制限・`requireServiceToken()` でアプリ用を断る。
- テスト（`tests/`）: アプリ用 `common_name` で `/api/meals` は通る・`/api/todos` は403・`/api/meals/pending` は403・secret 無しなら今と同じ。

### 5.2 送信の重複を防ぐ（冪等キー）

アプリは通信が切れたら同じ記録を再送する。サーバーが届いたのに応答が返らなかった場合、二重に記録される。

- migration `0038_meal_client_request_id.sql`（次の番号。`db/index.ts` の `ensureSchema()` と schema version も上げる）:

  ```sql
  ALTER TABLE meals ADD COLUMN client_request_id TEXT;
  CREATE UNIQUE INDEX IF NOT EXISTS meals_client_request_idx ON meals(client_request_id) WHERE client_request_id IS NOT NULL;
  ```

- `POST /api/meals` に任意のフィールド `clientRequestId`（UUID）。同じ値の食事が既にあれば、写真を保存せず `200 { id, day, status, duplicate: true }` を返す（新規は今どおり 201）。
- 写真を R2 に置く前に D1 を見る（R2 に孤児を作らない）。同時に2つ届いた場合は INSERT の一意制約で片方が失敗 → その R2 オブジェクトを消して既存を返す。

### 5.3 軽い状態確認

解析が終わったかを見るために `GET /api/meals?date=` を繰り返すと、1回で 10本前後のクエリ（食事・確認待ち・店・マイメニュー・自分の食品・目標・体重…）を読む。

- `GET /api/meals/status?ids=<uuid>,<uuid>…`（最大20件）→ `{ meals: [{ id, status, updatedAt }] }`。`SELECT id, status, updated_at FROM meals WHERE id IN (...)`（主キーで引くので読む行は件数分だけ）。
- アプリは状態が変わった食事があったときだけ、その日の `GET /api/meals?date=` を取り直す。

### 5.4 成分表を端末にまとめて渡す

- `GET /api/meals/foods/export` → `{ version, foods: [{ code, name, source, per100 }] }`（自分の食品を含む全件。約2,500件・数百KB、gzip で約100KB）。
- `version` は `food_composition` の件数と、自分の食品の最終更新時刻から作る文字列。`GET /api/meals/foods/export?version=<手元の版>` で同じなら `304`（その判定のために読むのは件数と最大時刻の2クエリ）。
- 1回あたり約2,500 reads。アプリは「起動時、前回から24時間以上たっていたら1回」だけ呼ぶ。1文字ごとの検索（1回 約2,500 reads）よりずっと少ない。
- 自分の食品をアプリで作った直後は、その分だけアプリの手元に足す（取り直さない）。

### 5.5 編集のぶつかり防止（推奨・段階2）

Web とアプリで同じ食事を直すと、後から保存した方が品目をまるごと上書きする。

- `PUT /api/meals/:id` に任意の `baseUpdatedAt`。今の `updated_at` と違えば 409「他の画面で直されました」。アプリは取り直して差分を見せる。
- `MealView` に `updatedAt` を足す（`meal-model.ts`）。

### 5.6 その他の小さな変更

- `/api/meals/*` の応答に `X-Meal-Api: 1`。
- `GET /api/meals/photos/:id` は今 `Cache-Control: private, max-age=86400`。写真は書き換えないので `private, max-age=31536000, immutable` に延ばす（アプリは自前の `ImageCache` を持つので必須ではない）。
- `docs/api-reference.md` に上の追加を書く。`docs/meal-log-design.md` の冒頭に「iPhone アプリは `~/Practice/meal-log`」の1行。

### 5.7 変えないもの

- 写真は JPEG・1枚 2MB まで・4枚まで（アプリが端末で縮小して守る）。
- 栄養の計算はサーバーがやり直す（アプリの計算は表示用）。

---

## 6. 端末内のデータ

SwiftData（キャッシュと送信待ち）＋ファイル（写真）。**正本ではない**ので、スキーマが変わったら消して取り直してよい（移行コードを書かない）。

### 6.1 モデル

```swift
/// 送信待ちの食事。送れたら消す。
@Model final class OutboxMeal {
    @Attribute(.unique) var clientRequestId: UUID   // §5.2 の冪等キー
    var createdAt: Date
    var eatenAt: Date
    var mealType: String          // breakfast/lunch/dinner/snack
    var placeKind: String         // home/out
    var placeName: String
    var placeLat: Double?
    var placeLng: Double?
    var note: String
    var photoFiles: [String]      // Application Support/Outbox/<uuid>/<n>.jpg（縮小済み）
    var photoTakenAt: [Date?]
    var pickedItemsJSON: String?  // 履歴・検索から（解析なしで確定）
    var menuItemsJSON: String?    // マイメニューから
    var menuId: String?
    var state: String             // queued / uploading / failed
    var attempts: Int
    var lastError: String
    var nextAttemptAt: Date
    var uploadTaskId: Int?        // バックグラウンド URLSession のタスク ID
}

/// 1日分の GET /api/meals の応答を丸ごと持つ（表示の即時化・オフラインで見る用）。
@Model final class DaySnapshot {
    @Attribute(.unique) var day: String  // YYYY-MM-DD（Asia/Bangkok）
    var json: Data                       // MealsModel の JSON そのまま
    var fetchedAt: Date
}

/// 成分表（読み取り専用コピー）。検索は端末内。
@Model final class FoodEntry {
    @Attribute(.unique) var code: String
    var name: String
    var searchKey: String         // ひらがな化・全角半角そろえ・空白除去した名前（§6.3）
    var source: String            // mext / custom
    var per100JSON: Data
}

/// 推移の応答（期間ごと）
@Model final class StatsSnapshot {
    @Attribute(.unique) var key: String  // "from_to"
    var json: Data
    var fetchedAt: Date
}
```

`UserDefaults`（`@AppStorage`）: 成分表の `version`・最後に取り込んだ時刻、写真ライブラリに保存する設定、既定の画面、最後に見た日。

Keychain: `baseURL`・`clientId`・`clientSecret`。

### 6.2 写真のファイル

| 置き場所 | 内容 | 消すとき |
| --- | --- | --- |
| `Application Support/Outbox/<clientRequestId>/` | 縮小済み JPEG（送るもの） | 送信が成功したとき |
| `Caches/Photos/<photoId>.jpg` | dashboard から取った写真 | OS に任せる＋200MB を超えたら古い順 |
| `Caches/Thumbs/<photoId>.jpg` | 一覧用の縮小（長辺 240px、端末で作る） | 同上 |

送ったばかりの食事は、サーバーの `photoId` が分かるまで Outbox のファイルを表示に使う（送信成功時に `Caches/Photos` へ移す…ではなく、`photoId` は応答に無いので、次に日を取り直した時点で Outbox の表示を外す）。

### 6.3 端末内の食品検索

- 正規化: カタカナ→ひらがな、全角英数→半角、小文字化、空白・「・」除去。成分表の名前（例「＜畜肉類＞ ぶた ［ひき肉］ 生」）は記号も除く。
- 一致の順: 前方一致 > 部分一致、自分の食品を先、名前が短い順（dashboard の `ORDER BY (source='custom') DESC, length(name)` と同じ考え）。
- 2,500件なら `FoodEntry` を起動時にメモリへ読んで線形検索で十分（1ms 程度）。
- **過去に食べた品目**も同じ検索欄に出す（`GET /api/meals/history?q=` は D1 を読むので、入力が止まって 400ms たってから1回だけ）。

---

## 7. 送信・同期

### 7.1 記録を送る（Outbox）

1. 「送る」を押した時点で、写真の縮小（§9）を終えて `OutboxMeal` を保存し、**画面はすぐ閉じる**（今日の画面に「送信中」の行が出る）。
2. `UploadService` が multipart の本文を**ファイルに書き**、バックグラウンド用 `URLSession`（`URLSessionConfiguration.background(withIdentifier: "com.hiraku.MealLog.upload")`）の `uploadTask(with:fromFile:)` で送る。アプリを閉じても OS が送り続ける。
3. フィールドは dashboard の `POST /api/meals` と同じ（`eatenAt` はタイムゾーン付き ISO、`photo` × n、`photoTakenAt` × n、`mealType`、`placeKind`、`placeName`、`placeLat`、`placeLng`、`note`、`pickedItems` / `menuItems`・`menuId`）＋ `clientRequestId`。
4. 応答:
   - 201 / 200（重複）→ Outbox から消し、その日のスナップショットを取り直す。
   - 400 / 413 / 415 → 再送しても直らない。`failed` にして、今日の画面の行に理由を出す（「直して送る」「消す」）。
   - 401 / 403 → 接続の問題。全件止めて、設定の「接続」に誘導するバナー。
   - 5xx / 通信エラー → `attempts` を増やし、`nextAttemptAt` を 30秒・2分・10分・30分・以後1時間 で再送。
5. 再送のきっかけ: アプリが前に来たとき・ネットワークがつながったとき（`NWPathMonitor`）・`BGAppRefreshTask`。

### 7.2 品目の保存・確定（オンライン必須）

- 確認画面の編集は端末内で持ち、「保存」「確定」で `PUT /api/meals/:id`（`items` 全件＋`confirm`）。
- 送れなければ画面に残したままエラーを出す（編集の Outbox は作らない。確定は戻せる操作なので、オンラインのときにやればよい。作りが重くなるのを避ける）。
- 409（解析中）: 「解析が終わってから直してください」。409（`baseUpdatedAt` 違い、§5.5）: 取り直して「他の画面で直されています。取り直しました」。

### 7.3 読み取り（キャッシュ優先）

| きっかけ | 取るもの |
| --- | --- |
| 起動・前に来た（前回から60秒以上） | 表示中の日の `GET /api/meals?date=`（確認待ちもここに入っている） |
| 日を切り替えた | その日のスナップショットを即表示 → 5分以上古ければ取り直す |
| 下に引いて更新 | 表示中の日 |
| 送信・保存・確定・削除の成功 | 対象の日 |
| 推移タブを開いた | `GET /api/meals/stats`（その期間で10分以内に取っていれば取らない） |
| 起動時（24時間に1回） | `GET /api/meals/foods/export?version=` |

**先読みはしない**（前後の日を勝手に取らない）。D1 の読み取りを使う操作は、人が何かしたときだけ。

### 7.4 解析の終わりを知る

Push が使えないので、アプリから見に行く。

- **前にいるとき**: 確認待ち（`pending` / `analyzing`）の食事があるときだけ、`GET /api/meals/status?ids=`（§5.3）を**60秒ごと・最大15分**。変わったらその日を取り直す。前から外れたら止める。
- **後ろにいるとき**: `BGAppRefreshTask`（いつ動くかは OS 次第。目安で数時間おき）で同じ状態確認をして、`ready` / `failed` になったものがあればローカル通知「食事の解析が終わりました（確認待ち 2件）」。通知をタップすると確認画面へ。
- Mac が寝ていれば解析は進まない。今日の画面の「解析待ち」の行に「Mac で解析待ち（○分前に送信）」と出し、長く待っている理由が分かるようにする。

### 7.5 D1 読み取りの見積もり（1日、ふつうに使って）

| 操作 | 回数/日 | 1回あたりの目安 | 計 |
| --- | --- | --- | --- |
| その日の取得 | 30 | 数十〜数百行 | 〜1万 |
| 状態確認 | 4食 × 15回 | 数行 | 〜300 |
| 成分表 | 1（多くは304） | 〜2,500 | 〜2,500 |
| 履歴検索 | 10 | 数百〜数千 | 〜2万 |

1日 5万行以下の見込み（上限 500万の1%）。**どの処理にも、繰り返しの上限（最大回数か時間）を付ける**ことを実装の決まりにする（無限ループで本番を止めないため）。

---

## 8. 画面と UI/UX

### 8.1 方針

- **親指で届く所に操作を置く。** 主なボタン（＋・送る・確定・保存）は画面の下側。上は見るための情報。
- **既定値を賢くして、触らずに送れるようにする。** 食事の種類・時刻・場所は写真と時刻から決まっていて、合っていればそのまま「送る」。
- **数字は大きく、増減はボタンとドラッグで。** キーボードは最後の手段。
- **待たせない。** 送信は Outbox、表示はキャッシュ、検索は端末内。通信中でも画面は止めない。
- iOS 26 の標準（Liquid Glass のタブバー・シート・`.searchable`・Dynamic Type・ダークモード・セマンティックカラー）に従う。独自のフォント・配色は作らない（gym-app と同じ）。アクセントカラーは1色。
- 触覚: 送信・確定は `.success`、削除は `.warning`、g の増減は `.selection`（`sensoryFeedback`）。
- 片手・縦向きのみ。iPhone だけ（`TARGETED_DEVICE_FAMILY = 1`）。

### 8.2 画面の地図

```text
TabView
├─ 今日 ─────────── 日の切り替え（左右スワイプ・カレンダー）
│    ├─ 食事の詳細 ─ 確認・修正（§8.5）
│    └─ 体重の入力シート
├─ 推移
├─ メニュー（マイメニュー・自分の食品の一覧。段階3で作成・編集）
└─ 設定（目標・接続・端末の状態・写真の保存・成分表の更新）

＋ボタン（tabViewBottomAccessory か、今日の画面右下に固定）
   └─ 記録シート: [撮る] [写真から] [マイメニュー] [履歴・検索]
          ├─ カメラ → 送る前シート
          ├─ 写真の選択 → 送る前シート
          ├─ マイメニュー → 量の調整 → 送る前シート（解析なしで確定）
          └─ 履歴・検索 → 選んだ品目の量 → 送る前シート（解析なしで確定）
```

### 8.3 今日

```text
┌─────────────────────────────┐
│ ‹  12月4日(木) 今日  ›   📅 │  ← 左右スワイプでも日が変わる
├─────────────────────────────┤
│ ⚠ 確認待ち 2件  解析待ち 1件 ›│  ← 確認が要るものがあるときだけ
├─────────────────────────────┤
│   あと 820 kcal              │  ← 大きく。超えたら「+150 kcal 超過」を赤で
│   ━━━━━━━━━━━━━━░░░░ 1,380/2,200 │
│ たんぱく質 あと 32g ━━━━░░   │
│ 脂質       +6g 超過 ━━━━━━  │
│ 炭水化物   あと 95g ━━━░░░   │
│ 塩分 7.2/7.5g  食物繊維 12/21g│  ← タップで23項目の一覧
│ 体重 68.4kg（昨日 -0.2）  ✎  │
├─────────────────────────────┤
│ 朝  2品 420kcal            ＋ │
│ [写真] トースト・目玉焼き  確定│
│ 昼  1品 650kcal            ＋ │
│ [写真] ガパオライス     確認待ち│  ← 状態のチップ
│ 夜                         ＋ │
│ [写真] 送信中… (圏外)          │  ← Outbox の行
│ 間食                       ＋ │
└─────────────────────────────┘
                           (＋)   ← 記録
```

- 上の要約は「1日」と「朝/昼/夜/間食」を切り替えられる（dashboard の §4.2 と同じ）。切り替えは要約の上のセグメント。
- 目標が未設定なら、目安の数字は dashboard と同じ仮の値で出し、「目標を設定」の小さなリンクを出す。
- 各食事の見出しの「＋」は、その食事の種類を決めた状態で記録シートを開く。
- 行の操作: タップ → 詳細。左スワイプ → 削除（5秒の「元に戻す」。サーバーへの DELETE は5秒後に送る。サーバー側に復元の API が無いため）。長押し → 「別の日・食事に複製」（`POST /api/meals/:id { action: "copy" }`）、「もう一度解析」。
- 下に引いて更新。

### 8.4 撮る（記録の主な流れ）

**カメラ（アプリ内、AVFoundation）**

- 開いた瞬間にシャッターを押せる状態（起動を待たない: カメラのセッションは＋シートを開いた時点で準備を始める）。
- 続けて最大4枚撮れる。撮った写真は下に小さく並び、タップで消せる。
- 「完了」で送る前シートへ。1枚撮って「完了」まで: **シャッター → 完了 の2タップ**。
- 撮った写真は（設定がオンなら）写真ライブラリにも保存（追加のみの権限 `NSPhotoLibraryAddUsageDescription`）。
- 位置: 撮った瞬間の位置を `CLLocationManager` で取る（使用中のみの許可。精度は100m で十分）。外食のときだけ使い、家では送らない。

**写真から**

- `PhotosPicker`（最大4枚）。撮影時刻と位置は画像データの EXIF（`CGImageSource`）から読む。読めなければ `PHAsset` の情報（ライブラリの読み取り許可がある場合のみ）→ いま。どれを使ったかを送る前シートに出す（dashboard の Web と同じ考え）。

**送る前シート（`.presentationDetents([.medium, .large])`）**

```text
┌─────────────────────────────┐
│ [写真][写真]                  │
│ 昼  [朝|昼|夜|間食]           │  ← 時刻から既定。セグメント
│ 12:34（撮影時刻）  変更 ›      │
│ 場所 [家|外食]                │  ← 昼・間食は外食、朝・夜は家が既定
│  最近の店: [ソムタム屋][食堂A][+]│ ← 外食のときだけ。横スクロールのチップ
│ メモ（任意）: 半分残した       │  ← 1行。解析の手がかりになる
│                               │
│ [          送る          ]    │  ← 大きく、下に固定
└─────────────────────────────┘
```

- 合っていれば**そのまま「送る」**。
- 最近の店は `MealsModel.recentPlaces`。位置が取れていれば、過去に同じ店で記録した位置に近い順に並べ替える（端末内の計算。店の位置は `meals.place_lat/lng`）。新しい店は「＋」で名前を入れる（地図リンクの解決は当面 Web）。
- 送ったら閉じて、今日の画面の該当する食事に「送信中」の行。

### 8.5 確認・修正（食事の詳細）

```text
┌─────────────────────────────┐
│ ← 昼 12:34 ソムタム屋  ⋯      │
│ [写真カルーセル（スクロールで縮む）]│
│ 確認待ち・解析 2分前           │
│ 確かめたいこと                 │  ← 解析の「本人に確かめたいこと」
│ ご飯は全部食べましたか？       │
│  [はい] [いいえ] [ひとこと   ] │
│ ほかに伝えること（任意）       │
│ [   答えて解析し直す   ]       │
├─────────────────────────────┤
│ ガパオライス（豚）  推定        │
│   ご飯 200g      336kcal  ›   │  ← 行タップで量のシート
│   豚ひき肉 80g   167kcal  ›   │
│   目玉焼き 50g   105kcal  ›   │
│ ＋ 食べたものを足す            │
├─────────────────────────────┤
│ 合計 650kcal P28 F24 C80  ›   │  ← タップで23項目
│ [   保存   ] [   確定   ]     │  ← 下に固定
└─────────────────────────────┘
```

- 品目の並びは dashboard の `meal_items` と同じ（料理 → 材料）。材料ごとに g を直す。料理全体の倍率（「半分食べた」= 全材料 ×0.5）もワンタップ。
- 解析の補足（`notes`）の「確かめたいこと」は、問いごとに はい・いいえ・ひとことで答え、「答えて解析し直す」で送る（答えはメモとは別に持つ。冒頭の「実装との違い」）。
- 左スワイプで品目を消す。並べ替えは無し（順番は意味を持たない）。
- 状態が `pending` / `analyzing` のあいだは編集させず、「Mac で解析中です」とだけ出す（サーバーも 409 を返す）。
- `failed` のときは理由と「もう一度解析」「手で入れる（食べたものを足す）」。
- 「⋯」: 時刻・食事の種類・場所を直す、写真を1枚だけ残す、複製、削除。

**量のシート（いちばん使う部品）**

```text
┌─────────────────────────────┐
│ ご飯（精白米 めし）            │
│          200 g               │  ← 大きな数字。左右ドラッグで ±1g ずつ
│     336 kcal  P5 F1 C74       │  ← その場で計算（per100 × g）
│ [−50][−10][−5]  [+5][+10][+50]│
│ [×0.5] [×0.75] [×1.5] [×2]   │
│ 茶碗1杯150g  大盛り250g        │  ← 単位があればチップ（マイメニューの unit）
│ [ キーボードで入れる ]  [完了] │
└─────────────────────────────┘
```

- 0g 以下・5,000g 超えはできない（dashboard の上限と同じ）。

**食べたものを足す（検索）**

- `.searchable` の画面。入力しながら端末内の成分表を即時検索（§6.3）。上に「よく食べる」（過去の品目）、下に成分表。
- 選ぶと量のシート（初期値は過去の品目ならその g、成分表なら100g）→ 追加。

### 8.6 マイメニュー・履歴から（写真なし）

- マイメニュー: 使用回数の多い順のリスト。タップ → 材料ごとの g を確認（量のシートと同じ部品）→ 送る前シート →「記録」で**解析なしの確定**。
- 履歴・検索: 検索欄＋候補（`GET /api/meals/history?mealType=`）。複数選べる（チェック）。選んだものの g を直して → 送る前シート → 確定。
- 写真は任意で1枚付けられる（記録に残すだけ。dashboard の #340 と同じ）。

### 8.7 推移

- 期間: 週 / 月 / 3か月（`GET /api/meals/stats` は最大92日）。左右スワイプで前の期間。
- グラフ（Swift Charts）: kcal の棒＋目標の線、PFC の積み上げ、塩分・食物繊維、体重の折れ線。グラフを指でなぞると、その日の値。
- 日をタップ → 今日タブのその日へ。

### 8.8 体重

- 今日の画面の体重の行をタップ → ホイール（0.1kg 刻み、前回の値から始める）＋体脂肪率（任意）→ 保存（`PUT /api/meals/body`）。

### 8.9 設定

- 目標: 現在の目標を表示。段階3で編集（それまでは「Web で設定」のリンク）。
- 接続: サーバー URL、client id（末尾だけ表示）、接続テスト、貼り付けで入れ直す、トークンの期限（手入力のメモ）。
- 端末の状態（§3.5）。
- 撮った写真をライブラリにも保存する（オン/オフ）。
- 成分表: 件数・版・最終更新、今すぐ更新。
- キャッシュを消す。

### 8.10 空・読み込み中・失敗の表示

| 状態 | 表示 |
| --- | --- |
| その日の記録が無い | 「まだ記録がありません」＋ 大きな「撮る」 |
| 初回で接続情報が無い | 接続の設定画面だけを出す（Mac で `push_connection.sh` を流すか、貼り付け） |
| 圏外 | 上に細い帯「オフライン — 送信待ち 2件」。キャッシュを表示 |
| 401 / 403 | 帯「接続できません（トークンを確認）」→ 設定へ |
| サーバー 5xx | 前のキャッシュのまま、帯「更新できませんでした」。自動では連打しない |

### 8.11 アクセシビリティ

- Dynamic Type で XXL まで崩れない（要約の数字は `minimumScaleFactor`）。
- 色だけで超過を表さない（「+6g 超過」の文字と記号）。
- 主要ボタンは 44pt 以上。VoiceOver のラベルを日本語で付ける（「昼、ガパオライス、650キロカロリー、確認待ち」）。

### 8.12 App Shortcuts（段階2）

- App Intents の `AppShortcutsProvider` で「食事を撮る」（カメラを開く）・「体重を記録」。アクションボタン・Siri・Spotlight から呼べる。拡張ではなくアプリ本体の機能なので、App ID を増やさない。

---

## 9. 写真の処理

`PhotoProcessor`（`ImageIO` だけで、UIKit の描画は使わない）:

1. 入力（カメラの `AVCapturePhoto` の `fileDataRepresentation()`、または PhotosPicker の `Data`。HEIC でもよい）。
2. `CGImageSourceCreateThumbnailAtIndex` で長辺 **1568px**（`kCGImageSourceThumbnailMaxPixelSize`、`kCGImageSourceCreateThumbnailWithTransform: true` で向きを反映）。
3. JPEG（品質 0.82）で書き出す。**位置などの EXIF は付けない**（位置は別フィールドで送る。写真そのものに残さない）。
4. 2MB を超えたら品質を 0.7 → 0.6 と下げて作り直す（dashboard の上限 2MB）。
5. 撮影時刻: EXIF の `DateTimeOriginal` ＋ `OffsetTimeOriginal`。オフセットが無ければ端末のタイムゾーンとみなす。
6. 一覧用のサムネイル（長辺 240px）も同時に作って `Caches/Thumbs` へ。

時刻と「日」の決め方:

- `eatenAt` はタイムゾーン付きの ISO 8601（`2026-12-04T12:34:00+07:00`）で送る。
- 食事の種類の既定は、`eatenAt` を **Asia/Bangkok** に直した時（`defaultMealType` と同じ境目: 5–10 朝、10–15 昼、15–17 間食、それ以外 夜）。日本に行っているときもタイの時刻で決まる（dashboard と揃える。§14-4）。

---

## 10. 技術構成

| 項目 | 選択 | 理由 |
| --- | --- | --- |
| 言語・UI | Swift 6 / SwiftUI | gym-app と同じ |
| 最小 iOS | 26.0 | gym-app と同じ。Liquid Glass・最新の SwiftUI を前提にできる |
| プロジェクト生成 | XcodeGen（`project.yml`。`.xcodeproj` は Git 管理外） | gym-app と同じ。自動再ビルドが `xcodegen generate` 後の `.xcodeproj` を使う |
| 状態管理 | `@Observable` の `AppModel` と、画面ごとの小さなモデル | 依存の少ない構成 |
| 端末内データ | SwiftData（キャッシュ・Outbox） | gym-app と同じ。正本ではないので移行は作らない |
| 通信 | `URLSession`（async/await）＋ バックグラウンド用セッション（写真の送信） | 外部ライブラリなし |
| グラフ | Swift Charts | 標準 |
| 外部パッケージ | **使わない** | 再ビルドを壊す要因を減らす（パッケージ解決の失敗・Xcode 更新時の非互換） |
| Bundle ID | `com.hiraku.MealLog` | |
| 表示名 | 「食事」 | ホーム画面で短く |

### 10.1 フォルダ構成

```text
meal-log/
  project.yml
  MealLog/
    App/            MealLogApp.swift, AppModel.swift, RootView.swift, BackgroundTasks.swift
    Core/
      API/          APIClient.swift, Endpoint.swift, APIError.swift, Multipart.swift
      API/DTO/      MealsModelDTO.swift, MealDTO.swift, NutrientsDTO.swift, TargetDTO.swift, StatsDTO.swift, FoodExportDTO.swift
      Auth/         CredentialStore.swift（Keychain）, ConnectionImporter.swift（Documents の JSON を取り込んで消す）
      Sync/         Outbox.swift, UploadService.swift（バックグラウンド URLSession の delegate）, StatusPoller.swift, Reachability.swift
      Store/        LocalModels.swift（§6.1）, DayRepository.swift, FoodCatalog.swift（検索）, ImageCache.swift
      Photo/        PhotoProcessor.swift, CameraController.swift（AVFoundation）, LocationProvider.swift
      Nutrition/    Nutrient.swift（23項目の定義。dashboard の meal-nutrients.ts の写し）, NutrientMath.swift（scale/sum/残り）, Targets.swift
      Time/         MealClock.swift（Asia/Bangkok の日・defaultMealType・defaultPlaceKind）
      Device/       ProvisioningInfo.swift, DeviceSyncStatus.swift（gym-app から移植）
    Features/
      Today/        TodayView.swift, DayPager.swift, SummaryCard.swift, MealSection.swift, MealRow.swift, InboxBanner.swift
      Capture/      AddSheet.swift, CameraView.swift, PhotoPickFlow.swift, SendSheet.swift, PlaceChips.swift
      Review/       MealDetailView.swift, ItemRow.swift, GramSheet.swift, FoodSearchView.swift, AnalysisNotesCard.swift, NutrientTable.swift
      Quick/        MenuPickView.swift, HistoryPickView.swift
      Trends/       TrendsView.swift, KcalChart.swift, PfcChart.swift, WeightChart.swift
      Body/         WeightSheet.swift
      Settings/     SettingsView.swift, ConnectionView.swift, SyncStatusView.swift, TargetsView.swift
    DesignSystem/   Haptics.swift, Formatters.swift（kcal・g の桁。meal-nutrients.ts の digits と同じ）
    Info.plist
  MealLogTests/
  scripts/          config.sh, lib_status.sh, rebuild_and_install.sh, push_connection.sh, launchd/com.hiraku.meallog.rebuild.plist.template
  docs/             DESIGN.md（この文書）, API.md（段階1で作る）
```

### 10.2 Info.plist に足すもの

| キー | 文言 |
| --- | --- |
| `NSCameraUsageDescription` | 食事の写真を撮るために使います。 |
| `NSPhotoLibraryAddUsageDescription` | 撮った食事の写真を写真ライブラリにも保存します（設定で止められます）。 |
| `NSLocationWhenInUseUsageDescription` | 外食のとき、最近行った店を近い順に出すために使います。 |
| `BGTaskSchedulerPermittedIdentifiers` | `com.hiraku.MealLog.refresh` |
| `UIBackgroundModes` | `fetch` |

写真ライブラリの読み取り許可は求めない（`PhotosPicker` は許可なしで使える）。

### 10.3 主な型（抜粋）

```swift
enum MealType: String, Codable, CaseIterable { case breakfast, lunch, dinner, snack }
enum PlaceKind: String, Codable { case home, out }
enum MealStatus: String, Codable { case pending, analyzing, ready, failed, confirmed }

/// 23項目。キーは dashboard の NutrientKey と同じ文字列（JSON をそのまま読む）
struct Nutrients: Codable, Equatable {
    var values: [String: Double]  // "kcal", "protein", … "cholesterol"
    func scaled(grams: Double) -> Nutrients   // per100 × grams / 100
    static func sum(_ list: [Nutrients]) -> Nutrients
}

struct MealItem: Codable, Identifiable {
    var id: String; var name: String; var nameTh: String; var grams: Double
    var source: String; var confidence: Double?; var portionNote: String
    var per100: Nutrients; var hasExtra: Bool; var ingredients: [Ingredient]
}

protocol MealsAPI {
    func day(_ day: String) async throws -> MealsModelDTO
    func status(ids: [String]) async throws -> [MealStatusDTO]
    func saveItems(mealId: String, items: [MealItem], confirm: Bool, baseUpdatedAt: String?) async throws
    func action(mealId: String, _ action: MealAction) async throws      // copy / reanalyze / keep_photo
    func delete(mealId: String) async throws
    func history(mealType: MealType?, query: String) async throws -> [HistoryCandidateDTO]
    func stats(from: String, to: String) async throws -> StatsDTO
    func foodsExport(version: String?) async throws -> FoodExportDTO?  // nil = 304
    func putBody(day: String, weightKg: Double, bodyFatPct: Double?) async throws
    func photo(id: String) async throws -> Data
}
```

`MealsAPI` をプロトコルにして、テストとプレビューは固定の JSON を返す実装を使う。

---

## 11. テスト

| 対象 | 方法 |
| --- | --- |
| DTO の読み込み | dashboard の `GET /api/meals` の実際の応答（個人情報を抜いた固定 JSON）を `MealLogTests/Fixtures/` に置いて Decode。dashboard 側で型を変えたら更新 |
| 栄養の計算 | `Nutrients.scaled` / `sum` が dashboard の `tests/meal-nutrients.test.mjs` と同じ値になる（同じ入力・期待値を写す） |
| 時刻 | Asia/Bangkok の日の境目、`defaultMealType` の境目（4:59/5:00/9:59/10:00/14:59/15:00/16:59/17:00）、日本時間で撮った写真 |
| 写真 | HEIC→JPEG、長辺1568、2MB 以下、EXIF の位置が残らない、向き |
| Outbox | 応答ごとの分岐（201/200重複/400/401/5xx/通信エラー）、再送間隔、冪等キーが再送で変わらない |
| 食品検索 | カタカナ/ひらがな、全角/半角、並び順 |
| スクリプト | 端末なし・ロック取得済み・5日未満の各場合に即終了すること（`bash -n` と手で） |

UI テストは作らない。画面はシミュレーターで目視（§13 の各段階の終わりに）、最後は実機で。

---

## 12. セキュリティとプライバシー

- client secret はリポジトリ・`config.sh`・ログに書かない。Mac はキーチェーン、iPhone は Keychain（`ThisDeviceOnly`）。
- スクリプトのログに `devicectl copy to` の送信元パス（一時ファイル）を出さない／一時ファイルは `mktemp` で作り `trap` で消す。
- アプリ用トークンでは `/api/meals` 以外を呼べない（§4.2）。端末を失くしたら Zero Trust でトークンを失効。
- 写真から EXIF の位置を消して送る。位置は外食のときだけ別フィールドで送る。
- このリポジトリは公開する。README / 設計書は公開してよい内容にとどめる（ホスト名・チーム名・client id を書かない）。

---

## 13. 実装の段階（PR 単位）

| 段階 | リポジトリ | 内容 | 終わりの目安 |
| --- | --- | --- | --- |
| 0 | — | 実機で確かめる: 無料署名で2つ目のアプリが入るか、Service Token で実機から `GET /api/meals` が通るか（curl で十分）、`devicectl copy to` で Documents に置けるか | §15 の項目に答えが出ている |
| D1 | dashboard | アプリ用トークンの権限（§5.1）＋ `X-Meal-Api`（§5.6）。Cloudflare でトークンを作り secret を入れる（ユーザー作業） | アプリ用トークンで `/api/meals` は200、`/api/todos` と `/api/meals/pending` は403 |
| D2 | dashboard | 冪等キー（§5.2）・状態確認（§5.3）・成分表のエクスポート（§5.4） | テストが通り、本番に出ている |
| 1a | meal-log | プロジェクトの雛形（`project.yml`・タブ・設定の接続画面）、`APIClient`・Keychain・接続の取り込み、`scripts/` 一式と LaunchAgent | 実機に自動で入り、今日の画面が dashboard の記録を表示する |
| 1b | meal-log | 撮る → 送る前シート → Outbox → バックグラウンド送信、今日の画面の「送信中」 | 機内モードで撮って、戻したら送られる。二重にならない |
| 1c | meal-log | 確認・修正（品目・量のシート・確定）、状態確認とローカル通知 | Web を開かずに、撮影から確定まで終わる |
| 2 | meal-log（＋dashboard §5.5） | 端末内の食品検索・食べたものを足す、マイメニュー・履歴から記録、複製・削除の取り消し、App Shortcuts | 写真なしの食事を30秒で記録できる |
| 3 | meal-log | 推移・体重・目標の編集・マイメニューの作成 | Web をほぼ開かなくてよい |
| 4（任意） | meal-log | ウィジェット（今日の残り kcal）・コントロール（カメラ起動） | §15 の上限を確かめてから |

段階 D1・D2 は dashboard の通常の流れ（ブランチ → PR → CI → マージ → デプロイ）。段階1以降はこのリポジトリ（GitHub に置くかは §14-5）。

---

## 14. 決めること（2026-12-04 すべて推奨どおりに決定）

| # | 決めること | 決定（推奨） | 採らなかった案 |
| --- | --- | --- | --- |
| 1 | 認証 | アプリ専用の Service Token、権限は `/api/meals` だけ（§4） | Access のログイン（WebView） |
| 2 | 撮った写真を写真ライブラリにも保存するか | 既定オン（端末のデータが消えても写真が残る） | オフ（ライブラリが食事写真で埋まる） |
| 3 | 外食の店を位置で並べるか（位置情報の許可） | 使う（使用中のみ、外食のときだけ） | 使わない（新しい順だけ） |
| 4 | 日本など別のタイムゾーンにいるときの「日」 | dashboard と同じく Asia/Bangkok で固定 | 端末のタイムゾーン（dashboard 全体の変更が要る） |
| 5 | このリポジトリを GitHub に置くか | 置く（private）。dashboard と同じく PR で進める | ローカルだけ |
| 6 | 確定の操作をオフラインでも受け付けるか | 受け付けない（オンラインで保存。作りを軽く） | 編集の Outbox を作る |
| 7 | アプリの表示名 | 「食事」 | 「Meal Log」 |

---

## 15. 実機で確かめること（段階0）

推測で書いた点。確かめてから段階1に入る。

1. 無料署名（Personal Team）で、Workout Log に加えて Meal Log を同じ端末に入れられるか（入れられるアプリ数・週の App ID 数の上限に当たらないか）。拡張を作ったときに数に入るか（段階4のため）。
2. 無料署名で `BGTaskScheduler`（バックグラウンドの更新）とバックグラウンド `URLSession` が動くか。
3. Service Token のヘッダーを付けた `URLSession` の要求が Access を通り、Worker で `common_name` が読めるか（collector と同じはずだが、端末から一度確かめる）。
4. `devicectl device copy to --domain-type appDataContainer` で `Documents/` にファイルを置けるか（gym-app でできているので、おそらく可）。

### 15.1 結果（2026-12-04、iPhone 実機・iOS 26 系・Xcode 27.0）

本物の Bundle ID `com.hiraku.MealLog` の使い捨て試験アプリ（リポジトリ外）で確かめた。

| # | 結果 | 確かめ方・補足 |
| --- | --- | --- |
| 1 | **可**（条件付き） | 端末には無料署名のアプリが既に3つあったため、2つを iPhone から削除してから入れた。`-allowProvisioningUpdates` で App ID・プロファイルは自動で作られた。「3つまで」の上限に実際に当たるかは**未確認**（試さずに消した）。拡張が数に入るかも**未確認**（段階4の前に確かめる） |
| 2a | バックグラウンド `URLSession`: **可** | 50MB のダウンロードをすぐ開始してホームに戻る → 38秒後に `handleEventsForBackgroundURLSession` でアプリが起こされ完了、通知も出た（アプリは後ろ）。なお `earliestBeginDate` を60秒後にした要求は、閉じている間17分以上動かず、前に来た時点で完了した（OS が後回しにする。→ Outbox は**すぐ開始**する。§7.1 のとおり） |
| 2b | `BGTaskScheduler`: 予約は**可**、実行は**未確認** | `submit` は成功（Info.plist の `BGTaskSchedulerPermittedIdentifiers`・`UIBackgroundModes: fetch` で足りた）。実行されるかは数時間〜翌日待って確かめる |
| 3 | **可** | アプリ用トークン `meal-log-ios`（Service Auth の専用ポリシー）で、Mac の curl と端末の `URLSession` の両方から `GET /api/meals` が 200。段階 D1 のデプロイ後（2026-12-04）、同じトークンで `/api/meals` は 200（`X-Meal-Api: 1`）、`/api/todos` と `/api/meals/pending` は 403。Worker が `common_name` を読めている |
| 4 | **可** | `devicectl device copy to --domain-type appDataContainer --domain-identifier com.hiraku.MealLog --destination Documents/…` で置け、アプリから読めた。接続ファイルの取り込み → 削除まで試した。逆向き（`copy from`）で `Library/Preferences` を読めるので、試験のログ確認にも使える |
