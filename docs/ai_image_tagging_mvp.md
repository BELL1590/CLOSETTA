# AI画像タグ付けMVP（Phase 5.32）

服の画像からカテゴリ・サブカテゴリ・色・季節・シーン・名前・メモの**候補**を
Gemini Vision で推定する「登録補助AI」。登録の手間を減らすことが目的。

## クレジット非消費の理由

登録補助でAIクレジットを消費させると登録をためらうため、**画像タグ付けは
クレジット非消費**とする（`consume_ai_credit` / `refund_ai_credit` は使わない）。

- AIコーデ提案：クレジット消費あり
- AI画像タグ付け：**非消費**（別枠の回数上限で管理）

## 利用上限（累計）

| プラン | 登録上限 | 画像タグ付け補助 |
|---|---|---|
| Free | 30件 | **30回まで** |
| Premium | 1000件 | **1000回まで** |

登録可能件数と同数まで補助AIを使える設計。MVPは累計回数（将来月次制に変更可能）。
上限判定は **Edge Function 側で必ず行う**（402 IMAGE_TAGGING_LIMIT_REACHED）。

## feature_usage_logs

- `feature_name: image_tagging` / `credit_cost: 0` / `credit_source: wardrobe_item_form`
- 記録タイミング：**AI API 呼び出しを開始した時**（失敗でも費用が発生しうるため）
- 画像未選択・上限到達・認証エラーなど **AI を呼ばないケースは記録しない**
- 使用回数は本人 select（RLS）で `UsageRepository` が集計し Settings に表示

## Edge Function `ai-image-tagging`

単一ファイル・**Verify JWT ON**。JWT から user_id 取得・service_role 使用。

### 入力（base64 方式）

```json
{
  "requestId": "uuid",
  "imageBase64": "base64...",
  "mimeType": "image/jpeg",
  "context": { "source": "wardrobe_item_form" }
}
```

- 許可 mimeType: `image/jpeg` / `image/png` / `image/webp`（他は 415）
- decode 後 **1MB 以下**（超過は 413）

### 出力

```json
{
  "success": true,
  "requestId": "uuid",
  "candidate": {
    "name": "白いブラウス", "category": "トップス", "subCategory": "ブラウス",
    "colors": ["白"], "seasons": ["春","夏"], "scenes": ["通勤","休日"],
    "memo": "軽い印象のトップスとして使いやすそうです"
  },
  "confidence": { "category": 0.86 },
  "warnings": [],
  "usage": { "used": 4, "limit": 30 }
}
```

### エラー

```
400 INVALID_REQUEST / 401 UNAUTHORIZED / 402 IMAGE_TAGGING_LIMIT_REACHED /
413 IMAGE_TOO_LARGE / 415 UNSUPPORTED_IMAGE_TYPE / 422 AI_INVALID_RESPONSE /
502 AI_PROVIDER_ERROR / 500 INTERNAL_ERROR
```

### trendTags（Phase 5.34B）

`candidate.trendTags` に active トレンド（`trend_keywords`）由来のタグが入る
（明確に該当する場合のみ・最大5件・Edge 側で active ラベル以外を除外済み）。
active 0件やトレンド取得失敗でもタグ付け本体は通常動作。候補プレビューに
「トレンド」行として表示し、反映すると `wardrobe_items.trend_tags` に保存される。
詳細は `docs/trend_dictionary_mvp.md`。

## Gemini Vision 設定

モデル優先順位（Secret 切り替え）:

```
1. GEMINI_IMAGE_TAGGING_MODEL
2. GEMINI_MODEL
3. gemini-2.5-flash-lite（既定）
```

API version は `GEMINI_API_VERSION`（既定 v1beta）。`GEMINI_API_KEY` 未設定時は
モック候補を返す（動作は継続）。

プロンプトの禁止事項：ブランド断定・価格推定・購入先提案・人物/体型/年齢/性別の
推測・背景の説明。出力は JSON のみ（taxonomy の選択肢を明示して制約）。

## 正規化

Edge 側で一次正規化（`ホワイト→白`・`仕事→通勤`・未知カテゴリ→`その他`・
シーンはアプリの選択肢 通勤/通学/休日/デート/旅行/面接/イベント へマップ）。
Flutter 側でも反映時に taxonomy を再検証する（最終防御。未知サブカテゴリは
null・未知の季節/シーンは捨てる）。

## 画像サイズ制限・API費用対策

- Flutter 側で送信前に **長辺512px・quality70・JPEG** に縮小
  （`ImageCompressionPresets.tagging*`。再エンコードで EXIF も除去）。
  タグ付けはカテゴリ・色などの候補取得が目的のため軽量で十分。
  **保存用画像の品質（既定 1600/82）は変更しない**（タグ付け送信時のみ軽量化）。
  精度が落ちる場合は長辺640px程度も候補。
- Edge 側でも 1MB 超過を 413 で拒否
- `temperature: 0.2` / `maxOutputTokens: 400`・JSON のみ
- Gemini Search / Grounding は使わない
- 低コストな Flash-Lite 系を優先（料金は変動するため具体額は固定記載しない）
- クレジット非消費でも **API 費用は発生する** → Free 30 / Premium 1000 の上限で保護
- 連打対策：解析中はボタン loading/disabled（1フォーム1リクエスト）

## Flutter 登録画面連携

- `ItemFormScreen`：画像選択エリア直下に **「画像から候補を入力」**
  （旧「写真からAIタグ付け（準備中）」を置き換え）
  - 画像未選択：disabled＋「画像を選ぶと候補入力を使えます」
  - 解析中：「画像から候補を作成しています...」
- 成功時：**候補プレビュー**（BottomSheet）→「反映する」でのみフォームへ反映
  （自動保存しない）。反映後 SnackBar「画像から候補を入力しました。内容を確認してください。」
- 反映対象：カテゴリ/サブカテゴリ/色/季節/シーン/名前/メモ
- 失敗時：「画像の解析に失敗しました。手入力で登録できます。」
  （**AI失敗で登録は止めない**）
- 上限時：プラン別メッセージ（手入力登録は継続可能）
- Settings 使用状況に「画像入力補助 n / 30回」を表示

## モデルは軽量推奨（Phase 5.33）

画像タグ付けは高精度な長文生成ではないため、**軽量モデルを推奨**：

```bash
supabase secrets set GEMINI_IMAGE_TAGGING_MODEL=gemini-2.5-flash-lite
```

優先順位は維持：`GEMINI_IMAGE_TAGGING_MODEL` → `GEMINI_MODEL` →
`gemini-2.5-flash-lite`（既定）。実機ログで `gemini-2.5-flash` が使われて
いた場合は `GEMINI_MODEL` が優先されている。タグ付けだけ軽量に寄せたいなら
`GEMINI_IMAGE_TAGGING_MODEL` を明示設定する（管理画面のモデル確認は
`GEMINI_MODEL` のみ対象のため、タグ付けモデルは実機ログで確認）。

## パフォーマンス計測（Phase 5.33）

実機の体感遅延の切り分け用に `debugPrint` で計測ログを出す
（画像base64・APIキー・JWT・個人情報は出さない）：

```
[perf][image-tagging] requestId=... compress_ms=... bytes=...
[perf][image-tagging] requestId=... function_ms=...   # Edge 呼び出し
[perf][image-tagging] requestId=... total_ms=...       # 圧縮＋呼び出し合計
[perf][item-save] itemId=... image_upload_ms=...       # Storage upload
[perf][item-save] itemId=... db_write_ms=...           # insert/update
[perf][item-save] itemId=... total_ms=...              # 保存全体
```

保存中は段階表示（「画像を保存しています...」→「アイテム情報を登録しています...」）
で体感遅延を軽減し、保存ボタンは disabled（二重送信防止）。

### Edge Function 内の内訳計測（Phase 5.33）

`function_ms`（Flutter が測る Edge 往復）が重い場合の内訳を、Edge 側でも
`performance.now()` で段階別に出す（Supabase Logs で確認）。秘密情報は出さない：

```
[perf][ai-image-tagging] requestId=... model=... outcome=success
  auth_ms=...          # JWT からユーザー特定（getUser）
  plan_usage_ms=...    # plan select ＋ usage count
  usage_count_ms=...   # feature_usage_logs の count のみ
  usage_insert_ms=...  # feature_usage_logs の insert のみ
  gemini_ms=...        # Gemini 呼び出し直前〜応答読み取りまで
  parse_ms=...         # 耐性 JSON パース
  total_ms=...         # ハンドラ全体
```

`outcome` は success / provider_error / invalid_response / call_error。
`gemini_ms` が支配的なら軽量モデル（`GEMINI_IMAGE_TAGGING_MODEL=gemini-2.5-flash-lite`）
へ切り替え、`plan_usage_ms` / `usage_*_ms` が重ければ index/接続を見直す。

## Supabase 手動適用

```cmd
supabase functions deploy ai-image-tagging   （Verify JWT ON）
supabase secrets set GEMINI_IMAGE_TAGGING_MODEL=gemini-2.5-flash-lite
```

`GEMINI_API_KEY` / `GEMINI_API_VERSION` は設定済みなら流用可。

## Known Issues / 将来拡張

- 全自動登録・複数画像同時解析・タグ付け結果の長期保存は未実装
- 上限は累計制（月次リセットは将来）
- Storage path 方式（登録済み画像の再解析）は将来拡張
- `gemini-2.5-flash-lite` の提供状況は変わりうる。使えない場合は
  `GEMINI_IMAGE_TAGGING_MODEL` を利用可能なモデルに変更（ai-provider-health は
  GEMINI_MODEL のみ確認のため、タグ付けモデルの疎通は実機で確認）
- ブランド特定・価格推定・EC連携・人物/体型診断は実装しない（v1 禁止事項）
