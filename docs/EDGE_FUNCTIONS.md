# CLOSETTA Edge Functions（Phase 2）

Deno 実装。`supabase/functions/`。AI APIキーは Edge Functions の
環境変数でのみ管理し、Flutter には置かない。v1初期は **モック出力ファースト**、
`AI_PROVIDER` / `WEATHER_PROVIDER` の切替で本番AI・本番天気に差し替える。

## 共通モジュール `_shared/`

| ファイル | 役割 |
|---|---|
| `cors.ts` | CORSヘッダ・OPTIONS対応 |
| `auth.ts` | JWTから認証ユーザー取得（未認証は null） |
| `response.ts` | success / error / validationError / unauthorized / limitReached |
| `validation.ts` | 必須/文字列/UUIDチェック・JSON body parse |
| `supabaseAdmin.ts` | user client / service role client（未設定エラー） |
| `aiPrompt.ts` | 共通プロンプト・JSON出力ルール・provider呼び出し（mock既定） |
| `aiOutputValidator.ts` | 出力JSON検証・登録外item_id除外・score範囲・URL/EC/禁止表現検査 |
| `usageLogger.ts` | 利用制限チェック + feature_usage_logs / ai_suggestions 保存 |

## 各 Function

### ai-outfit（認証必須）
入力 `{ scene, mood, use_item_ids, avoid_item_ids, weather_enabled }`。
処理：認証→入力検証→wardrobe取得→location/weather取得→利用制限→プロンプト生成→
(実AI or モック)→出力検証→**登録外item_id除外**→ai_suggestions/feature_usage_logs保存→返却。
出力は仕様のコーデJSON（outfit_title/items/weather_point/style_comment/caution/score）。

### ai-diagnosis（認証必須）
入力 `{ diagnosis_type }`（simple_closet / color_balance / cost_per_wear）。
統計はサーバー集計、コメントは mock-first。出力に item_count / top_colors /
top_categories / underused_items / cost_comment / advice。

### ai-shopping-check（認証必須）
入力 `{ purchase_memo_id }`。色・カテゴリで手持ちと比較し、similarity/compatibility/
recommendation を返す。purchase_check_results に保存。

### get-weather（認証必須・Phase 5.15/5.16 で weather-fetch を置換）
入力 `{ user_id, lat, lon }`（body または URL query の両対応）。WeatherAPI.com で取得し
weather_cache にキャッシュ。**単一ファイル実装（`_shared` を import しない・Dashboard デプロイ用）**。
旧 weather-fetch は廃止済み（リポジトリから削除）。

### share-card-text（認証必須）
入力 `{ card_type, source_id }`。投稿文＋ハッシュタグを生成（mock-first）。
**フリマ出品文・販売文・商品リンクは生成しない。**

### log-event（認証任意）
入力 `{ event_name, properties }`。analytics_events に保存。匿名は anonymous_id。

## エラー形式

```json
{ "error": "メッセージ", "code": "VALIDATION_ERROR | AUTH_REQUIRED | LIMIT_REACHED | null" }
```

上限到達は HTTP 402 + `{ "limit_reached": true, "is_premium": bool }`。

## 環境変数（supabase secrets set）

`SUPABASE_SERVICE_ROLE_KEY`（自動注入）/ `AI_PROVIDER`（mock|openai|gemini）/
`OPENAI_API_KEY` / `GEMINI_API_KEY` / `WEATHER_PROVIDER`（mock|open-meteo）/
`OPEN_METEO_BASE_URL`。

## モックから本番AIへの差し替え

1. `supabase secrets set AI_PROVIDER=openai OPENAI_API_KEY=sk-...`
2. `aiPrompt.ts` の `callAiJson()` が実AIを呼ぶ（null以外を返す）
3. 出力は `aiOutputValidator.validateOutfit()` を必ず通し、登録外item_idを除外
4. 天気は `WEATHER_PROVIDER=open-meteo` で本番取得に切替

## デプロイ

```bash
supabase functions deploy ai-outfit ai-diagnosis ai-shopping-check \
  get-weather share-card-text log-event
```
`log-event` のみ `verify_jwt=false`（config.toml）。
