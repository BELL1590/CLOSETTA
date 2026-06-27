# CLOSETTA API 仕様（Edge Functions）

すべて Supabase Edge Functions（Deno）として実装。
Flutter からは `supabase.functions.invoke('<name>', body: {...})` で呼ぶ。
**AI APIキーは Edge Functions 側のみで使用し、アプリには置かない。**

## 共通事項

- 認証: `Authorization: Bearer <access_token>` を付与（`log-event` を除き必須）
- 入力JSONを検証し、不正なら 400 を返す
- 成功時は `feature_usage_logs` / `ai_suggestions` に保存する前提
- エラー形式:

```json
{ "error": "メッセージ", "code": "ERROR_CODE_or_null" }
```

- 利用上限到達時: HTTP 402 + `{ "error": "...", "code": "LIMIT_REACHED", "limit_reached": true, "is_premium": false }`

---

## ai-outfit

AIコーデ提案を生成（**登録済みアイテムのみ使用**）。

入力:

```json
{
  "scene": "通勤",
  "mood": "きれいめ",
  "use_item_ids": [],
  "avoid_item_ids": [],
  "weather_enabled": true
}
```

出力:

```json
{
  "outfit_title": "雨の日のきれいめ通勤コーデ",
  "weather_summary": "今日は雨予報で、降水確率が60%あります。",
  "items": [
    { "item_id": "item_001", "role": "トップス", "reason": "白で清潔感があり通勤向け" }
  ],
  "weather_point": "雨予報なので濡れにくい靴と折りたたみ傘を優先しました。",
  "style_comment": "白と黒を軸にしたきれいめな組み合わせです。",
  "caution": "白い靴や裾の長いボトムスは汚れやすいので注意。",
  "score": 84
}
```

処理: 認証確認 → 利用回数チェック → 服取得 → 天気取得 → プロンプト生成 →
AI生成 → 出力JSON検証 → 登録外 item_id 除外 → 保存 → 返却。

---

## ai-diagnosis

簡易/詳細クローゼット診断。入力 `{ "diagnosis_type": "simple_closet" }`。
出力: 登録点数 / よく使う色 / 多いカテゴリ / 未着用 / コスパの悪い服 / AIコメント。

## ai-shopping-check

購入予定と手持ちの相性確認。入力 `{ "purchase_memo_id": "uuid" }`。
出力: 類似度 / 相性スコア / おすすめ度（ok/hold/skip） / 似た服id / AIコメント。

## weather-fetch

地域の天気取得・キャッシュ。入力 `{ "location_id": "uuid" }`。
Open-Meteo から取得し `weather_forecasts` に保存。出力は天気1日分。

## share-card-text

SNS共有用の投稿文・ハッシュタグ生成。
入力 `{ "card_type": "weather_outfit", "source_id": "uuid" }`。
出力 `{ "text": "...", "hashtags": ["#CLOSETTA", ...] }`。

## log-event

アプリ内イベント保存（未ログインも可）。
入力 `{ "event_name": "item_added", "properties": {} }`。出力 `{ "ok": true }`。

---

## AIの禁止ルール（プロンプト/出力）

- 持っていない服をメイン提案しない
- ECサイト・商品リンクを出さない
- 「新しく買いましょう」と強く促さない
- 「似合わない」と断定しない / 体型・容姿を否定しない
- 顔写真診断・パーソナルカラー診断へ誘導しない
- フリマ出品を促さない
