# CLOSETTA API 仕様（Edge Functions / Phase 2）

すべて Supabase Edge Functions（Deno）。Flutter からは
`supabase.functions.invoke('<name>', body: {...})` で呼ぶ。
**AI APIキーは Edge Functions 側のみで使用し、アプリには置かない。**

## 共通事項

- 認証：`Authorization: Bearer <access_token>`（`log-event` 以外は必須）
- 入力JSONを検証し、不正は 400（`code: VALIDATION_ERROR`）
- エラー形式：`{ "error": "メッセージ", "code": "..." | null }`
- 上限到達：HTTP 402 + `{ "code":"LIMIT_REACHED", "limit_reached":true, "is_premium":bool }`
- 成功時は `feature_usage_logs`、AI系は `ai_suggestions` に保存

| Function | 認証 | 主用途 |
|---|---|---|
| ai-outfit | 必須 | AIコーデ提案 |
| ai-diagnosis | 必須 | クローゼット診断 |
| ai-shopping-check | 必須 | 買い物前チェック |
| weather-fetch | 必須 | 天気取得・キャッシュ |
| share-card-text | 必須 | SNS投稿文生成 |
| log-event | 任意 | イベント保存 |

---

## ai-outfit

入力：
```json
{ "scene": "通勤", "mood": "きれいめ", "use_item_ids": [], "avoid_item_ids": [], "weather_enabled": true }
```
出力：
```json
{
  "outfit_title": "雨の日のきれいめ通勤コーデ",
  "weather_summary": "今日は雨予報で、降水確率が60%あります。",
  "items": [{ "item_id": "uuid", "role": "トップス", "reason": "..." }],
  "weather_point": "雨予報なので、濡れにくい靴と折りたたみ傘を優先しました。",
  "style_comment": "...", "caution": "...", "score": 84, "used_today": 1
}
```
**items の item_id は登録済みのみ（登録外は除外）。**

## ai-diagnosis

入力 `{ "diagnosis_type": "simple_closet" }`（simple_closet / color_balance / cost_per_wear）。
出力：`{ diagnosis_type, summary, item_count, top_categories[], top_colors[], underused_items[], cost_comment, advice }`

## ai-shopping-check

入力 `{ "purchase_memo_id": "uuid" }`。
出力：`{ recommendation_level(ok|hold|skip), similar_items[], compatibility_score, similarity_score, ai_comment }`

## weather-fetch

入力 `{ "location_id": "uuid" }`。3時間以内のキャッシュを再利用。
出力：`{ weather_label, temperature, temp_max, temp_min, precipitation_probability, humidity, wind_speed, uv_index, area_label, cached }`

## share-card-text

入力 `{ "card_type": "weather_outfit", "source_id": "uuid" }`。
出力 `{ "text": "...", "hashtags": ["#CLOSETTA", ...] }`。
**フリマ出品文・販売文・商品リンクは生成しない。**

## log-event

入力 `{ "event_name": "item_added", "properties": { "main_category": "トップス" } }`。
出力 `{ "ok": true }`。未ログインは `anonymous_id` で計測可。

---

## AIの禁止ルール（プロンプト/出力）

- 持っていない服をメイン提案しない / ECサイト・商品リンクを出さない
- 過度な購入誘導をしない /「似合わない」等で体型・容姿を否定しない
- 顔写真診断・パーソナルカラー診断へ誘導しない / フリマ出品を促さない
