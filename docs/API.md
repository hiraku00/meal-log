# アプリが使う API

契約の正本はサーバー側（dashboard の `docs/api-reference.md` と `app/lib/meal-model.ts`）。ここは、このアプリが呼んでいるものの一覧。

認証はヘッダー `CF-Access-Client-Id` / `CF-Access-Client-Secret`。転送（302）には従わず、認証の失敗とみなす。応答の `X-Meal-Api` がアプリの対応版（1）より大きければ、更新が必要と表示する。

| 呼び出し | 使う所 | アプリ側の型 |
| --- | --- | --- |
| `GET /api/meals?date=` | 今日の画面（体重の前回差に `body.previous` を使う。無い版では出さない） | `MealsModelDTO`（`MealLog/Core/API/DTO.swift`） |
| `GET /api/meals/photos/:id` | 一覧の写真 | JPEG |
| `POST /api/meals`（multipart。`clientRequestId` 付き） | 撮影した記録の送信 | 201 / 200（送り済み）の `{id,day,status}`。400・413・415 は直らない失敗、401・403 は接続情報の問題、ほかは送り直す（`Core/Sync/UploadOutcome.swift`） |
| `POST /api/meals`（`menuItems`・`menuId` / `pickedItems`） | マイメニュー・履歴・検索からの記録（解析なしで確定） | 同上 |
| `POST /api/meals/place-link` | 貼った地図リンクから店名を読む（入力が止まってから1回） | `PlaceLinkDTO` |
| `PUT /api/meals/:id` | 品目の保存・確定（品目は全件送る。使わないフィールドもそのまま返す）。メモ（`note`）も送る。開いたときの `updatedAt` を `baseUpdatedAt` で送り、ほかの画面で直されていたら 409（`code: "stale"`）→ 読み直すか上書きするかを聞く | `MealUpdate`（`Core/API/MealEdit.swift`） |
| `POST /api/meals/:id`（`reanalyze`。`note`・`answers: [{question, answer}]`）・`DELETE /api/meals/:id` | 解析し直す（確かめたいことへの答えはメモとは別に送る。食事の応答の `answers` で返る）・消す | - |
| `POST /api/meals/:id/photos`・`DELETE …?photoId=` | 記録した食事の写真を足す・差し替える・消す（「保存」「確定」のときに送る。1枚だけ残すも削除で行う） | - |
| `PUT /api/meals/item-images`・`GET /api/meals/item-images/:id` | 履歴の品目の画像を差し替える・表示 | `HistoryItemDTO.imageId` / `photoId` |
| `GET /api/meals/status?ids=` | 解析待ちがあるときだけ。前では60秒ごと最大15回。写真を直してから保存するときは、ぶつかりの確認に1件だけ読む（送る前と後） | `MealStatusDTO` |
| `GET /api/meals/history?mealType=&q=` | 履歴の候補（入力が止まってから1回）。品目には最後に記録した場所が付く | `HistoryDTO`（`Core/API/FoodDTO.swift`） |
| `GET /api/meals/foods/export?version=` | 成分表を端末に取る（確認は1日1回まで。同じ版は304） | `FoodExportDTO` |
| `POST /api/meals/:id`（`copy`） | 確定した食事を別の時刻・食事に複製 | - |
| `PUT /api/meals/body`・`DELETE …?day=` | 体重・体脂肪率の保存と削除 | - |
| `GET /api/meals/targets?date=`・`PUT /api/meals/targets` | 目標の読み込みと保存 | `TargetRow`（`Core/Nutrition/Targets.swift`） |
| `GET /api/meals/stats?from=&to=` | 推移（同じ期間は10分覚える） | `StatsDTO` |
| `POST /api/meals/menus`・`PUT` / `DELETE /api/meals/menus/:id` | マイメニューの作成・編集・削除 | `MenuInput`（`Core/API/APIClient+Stage3.swift`） |
