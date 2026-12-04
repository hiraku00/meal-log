# アプリが使う API

契約の正本はサーバー側（dashboard の `docs/api-reference.md` と `app/lib/meal-model.ts`）。ここは、このアプリが呼んでいるものの一覧。

認証はヘッダー `CF-Access-Client-Id` / `CF-Access-Client-Secret`。転送（302）には従わず、認証の失敗とみなす。応答の `X-Meal-Api` がアプリの対応版（1）より大きければ、更新が必要と表示する。

| 呼び出し | 使う所 | アプリ側の型 |
| --- | --- | --- |
| `GET /api/meals?date=` | 今日の画面 | `MealsModelDTO`（`MealLog/Core/API/DTO.swift`） |
| `GET /api/meals/photos/:id` | 一覧の写真 | JPEG |
