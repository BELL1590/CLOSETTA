# AIコーデ提案MVP（Phase 5.31）

登録済みクローゼットアイテム・天気・気温・季節・シーンから、今日のおすすめコーデを
AIに提案させる。**画像AI解析は使わない**（テキスト情報のみ）。AIクレジット基盤
（Phase 5.30）と接続し、利用時に 1 消費・失敗時に返却する。

## 全体像

```
Home「今日のコーデを作る」→ AiOutfitScreen
  → シーン選択・任意メモ・天気反映
  → 生成ボタン
     → アイテム < 3 なら消費せず案内
     → ai-outfit Edge Function（requestId）
        → consume_ai_credit（1消費）
        → AI生成（Gemini or モック）
        → item_id 検証（登録外除外）
        → 失敗なら refund_ai_credit
     → 成功: 結果カード表示 + 残高更新
```

## Edge Function `ai-outfit`

- 単一ファイル（`_shared` import なし）・**Verify JWT ON**。
- 本人は JWT から特定（body の user_id は受け取らない）。
- Secrets: `SUPABASE_URL` / `SUPABASE_SERVICE_ROLE_KEY` /（任意）`GEMINI_API_KEY`。
  **AI キーは Flutter に置かない。**

### 入力

```json
{ "requestId": "uuid", "scene": "普段着", "note": "今日は外出が多い" }
```

`scene` / `note` は任意（scene 既定 `普段着`）。`requestId` は必須。

### 処理フロー

1. CORS/OPTIONS → 2. JWT→user → 3. requestId 必須（無ければ 400 VALIDATION_ERROR）
4. `wardrobe_items`（本人・owned・非archived）/ `weather_cache`（最新1件）取得
5. アイテム **< 3 なら 400 ITEM_NOT_ENOUGH**（クレジット消費しない）
6. `consume_ai_credit` RPC（AI 呼び出し直前に 1 消費）
7. 残高不足なら **402 INSUFFICIENT_CREDIT**（AI を呼ばない・返却不要）
8. AI 生成（`GEMINI_API_KEY` があれば gemini-1.5-flash、無ければ手持ちからモック）
9. JSON parse → **item_id をサーバー側で検証**（`selectedItemIds`/`items[].itemId`/
   `alternatives` を本人の wardrobe と照合し、登録外は除外）
10. 有効アイテムが空 → `refund_ai_credit` → **422 AI_INVALID_RESPONSE**
11. AI 例外 → `refund_ai_credit` → 500
12. 成功 → 結果 + `balance_after` を返す

### AI に渡すデータ（最小限）

- wardrobe: `id / item_name / main_category / sub_category / color / brand /
  season / scene / memo`（**画像URLは渡さない**）
- 天気: `prefecture / city / current_temp_c / max_temp_c / min_temp_c /
  condition_text / daily_chance_of_rain`（無ければ天気なしで生成）

### プロンプト（要旨）

- 役割: CLOSETTA のコーデAI。**登録済み itemId 以外は使わない**。
- 禁止: 存在しない服の提案／EC商品・購入リンク・ブランド購入提案／
  体型・年齢・性別の決めつけ／過度な断定／天気が無い時の天気断定。
- 寒暖差・降雨の可能性は注意点に含める。**出力は指定 JSON のみ**。

### 出力 JSON schema（AI → Edge）

```json
{
  "title": "string", "summary": "string",
  "selectedItemIds": ["uuid"],
  "items": [{"itemId":"uuid","role":"string","reason":"string"}],
  "weatherReason": "string", "stylingTips": ["string"],
  "alternatives": [{"replaceItemId":"uuid","alternativeItemId":"uuid","reason":"string"}],
  "caution": "string", "confidence": 0.82
}
```

Edge は検証後、既存 Flutter モデルが読む snake_case（`outfit_title` / `weather_summary` /
`items[].item_id` / `weather_point` / `style_comment` / `caution` / `score`）へ整形し、
`request_id` / `balance_after` / `selected_item_ids` / `styling_tips` / `alternatives` /
`confidence` を付けて返す。

## item_id 検証（二重防御）

- **サーバー側**: `items[].itemId` / `alternatives` を本人 wardrobe と照合。登録外は除外。
  有効アイテムが 0 なら生成失敗（返却 + 422）。
- **クライアント側**: `AiOutputValidator.filterOwnedItems` で表示前に再フィルタ。
  登録外 item_id は表示しない・混じってもクラッシュしない。

## クレジット消費/返却

- 消費は **AI 呼び出し直前**（`consume_ai_credit`・requestId で二重消費防止）。
- 返却する: AI 通信失敗 / timeout / JSON parse 失敗 / schema 不正 / item_id 検証失敗 /
  Edge 内部エラー（`refund_ai_credit`）。
- 返却しない（AI 前に弾く＝消費なし）: アイテム不足 / requestId 欠落 / 認証エラー /
  残高不足。
- 同一 requestId の二重消費は RPC の idempotency で防止（結果再利用は MVP では未対応）。

## Flutter 側

- `AiRepository.generateOutfit({requestId, scene, note})`:
  ai-outfit を呼び、402/`INSUFFICIENT_CREDIT`→`InsufficientCreditError`、
  400/`ITEM_NOT_ENOUGH`→`NotEnoughItemsError`、422/`AI_INVALID_RESPONSE`→
  `AiInvalidResponseError` に変換（`mapOutfitError`）。
- `AiOutfitService.generate`: requestId を内部発行（1タップ=1消費）・note 受け渡し。
- `AiOutfitScreen`: シーン/気分/天気/メモ → 生成。生成前に手持ち < 3 なら消費せず案内。
  成功/返却後に `invalidateAiCreditState(container)` で `AI n回` 表示を更新。
- `Home`「今日のコーデを作る」→ `/ai-outfit`（既存導線）。

## エラー文言

- 残高不足: 「AIクレジットが不足しています／リワードで回復するか、今後追加予定の
  プランをご利用ください。」
- アイテム不足: 「AIコーデを作るには、もう少しアイテム登録が必要です／
  トップス・ボトムス・靴などを登録してからお試しください。」
- AI失敗（返却済み）: 「AIコーデの作成に失敗しました／AIクレジットは返却されました。
  時間をおいてもう一度お試しください。」

## Supabase 手動適用が必要なもの

```
functions: supabase functions deploy ai-outfit
  Dashboard デプロイ時:
    Verify JWT: ON
    Secrets: SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY /（任意）GEMINI_API_KEY
  ※ GEMINI_API_KEY 未設定でも動作する（手持ちからのモック生成）。
    実 AI を使う場合のみ設定する。
migration: 追加なし（Phase 5.30 の consume/refund RPC を利用）
```

## 実機確認

- Home → AIコーデ画面へ遷移できる
- アイテム < 3 で生成 → クレジット消費されない・不足案内
- アイテム登録後に生成 → コーデ表示・`AI n回` が 1 減る
- 失敗時にクレジットが戻る（`AI n回` が復帰）
- 登録外 item_id が表示されない

## 結果保存（将来案・未実装）

```
ai_outfit_results(id, user_id, request_id, title, summary,
  selected_item_ids jsonb, result jsonb, weather_snapshot jsonb, created_at)
```

現状は既存の `outfits`（saveAiOutfit）への任意保存のみ。長期保存の本格実装は将来。

## Known Issues / 将来拡張

- 画像AI解析・写真からの自動認識は未実装（本 Phase はテキストのみ）。
- 本格 Paywall は未実装（残高不足は SnackBar 案内）。
- 同一 requestId の**結果再利用**は未対応（二重消費防止のみ）。
- Free 月次自動付与・Premium 更新付与は未実装（Phase 5.30 の Known Issues）。
- EC連携・商品検索・アフィリエイト・SNS投稿は実装しない（v1 禁止事項）。
