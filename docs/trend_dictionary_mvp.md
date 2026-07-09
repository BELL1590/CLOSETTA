# Trend Dictionary MVP（Phase 5.34B）

服のトレンドを**アプリ更新なしで差し替える**ための辞書。固定 taxonomy
（カテゴリ・色・季節・シーン）はアプリ内で安定管理し、時期で変わるトレンドだけを
Supabase の `trend_keywords` で管理して、AI画像タグ付け・AIコーデ提案の
Edge Function（service_role）から参照する。

このフェーズは土台のみ：辞書テーブル・取得ヘルパ・プロンプト注入・
`trendTags` の受け皿まで。自動収集・管理画面・cron 更新はやらない。

## DB スキーマ（migration `0018_trend_dictionary.sql`）

`public.trend_keywords`:

| カラム | 内容 |
|---|---|
| keyword / normalized_keyword | 表記 / 正規化キー（unique の一部） |
| label_ja / label_en | 表示名（AI には label_ja を渡す） |
| trend_type | style / item / color / material / silhouette / scene / pattern / brand_context / other |
| season | spring / summer / autumn / winter / all |
| target_gender | all / women / men / unisex |
| source | manual（将来: trends API 等） |
| score | 0〜100（降順で AI に渡す優先度） |
| status | 下記 |
| valid_from / valid_until | 有効期間（until null = 無期限） |

- unique: `(normalized_keyword, trend_type, season, target_gender)`
- index: `(status, score desc)` / `(status, valid_from, valid_until)` / `(trend_type)`
- updated_at は既存 `set_updated_at()` トリガを再利用
- **RLS 有効・ポリシーなし** = クライアント（authenticated/anon）は
  読み書き不可。参照は Edge Function（service_role）のみ

### status の意味

```
candidate: 候補。まだAIには基本使わない
active:    AIに渡す
expired:   古い。保持はするがAIには渡さない
rejected:  不採用。再出現しても自動採用しない候補
```

### wardrobe_items.trend_tags（推奨A）

```sql
alter table public.wardrobe_items
  add column if not exists trend_tags text[] not null default '{}';
```

アイテムごとに「登録当時のトレンドタグ」を保持（後の検索・分析・
「トレンド寄りアイテム」判定に使える）。既存アイテムは default '{}' で影響なし。

## 初期 seed（冪等 upsert）

active: シアー素材(75)・リネン(70)・スポーツミックス(70)・ワイドパンツ(65) /
candidate: アイスブルー(60)・ユーティリティ(60)。
MVPは流行の正確性より機能接続確認を優先した安全な候補。

## 取得ヘルパ `fetchActiveTrendKeywords`

単一ファイル方針（Dashboard デプロイ・`_shared` import なし）のため、
**ai-image-tagging / ai-outfit の両方に同一仕様で実装**（変更時は両方同期）。

取得条件: `status='active'` かつ `valid_from <= today` かつ
`(valid_until is null or valid_until >= today)`、`score desc`、limit 20
（season 指定時は `season in (指定, 'all')`）。

**失敗しても AI 機能は止めない**：`[trend-dictionary] fetch failed feature=... reason=...`
をログして空配列で続行。成功時は `[trend-dictionary] feature=... active_count=N`。
秘密情報・JWT・service_role・個人情報は出さない。

## AI画像タグ付けでの参照（ai-image-tagging）

- プロンプトに「現在のトレンド候補」一覧（label_ja / type / season / score）と
  ルール（明確に判断できる場合のみ・無理に付けない・候補の名称のみ・
  候補にない名前は返さない）を注入
- responseSchema に `trendTags`（`enum: activeTrendLabels`）を追加。
  **active 0件時は enum を固定せず項目ごと省略**（Gemini は空 enum 不可）
- Edge 側で `trendTags` を active ラベルと照合し、未知・AI創作タグを除外
  （最大5件）。`candidate.trendTags` として返却
- 成功ログ: `[ai-image-tagging] requestId=... ok category=... trendTags=N`

## AIコーデでの参照（ai-outfit）

プロンプトにトレンド候補と使い方（手持ち服に合う場合のみ・優先しすぎない・
購入誘導しない）を注入。**レスポンス形式は非変更**（提案文に自然に反映されるだけ）。
将来 `appliedTrendTags` をレスポンスへ追加する拡張候補あり。

## Flutter 側

- `AiImageTaggingCandidate.trendTags`（欠損/null→[]・文字列以外は除外。
  Edge でフィルタ済みの前提で受け取る）
- 候補プレビュー（BottomSheet）に「トレンド」行（`/` 区切り・空なら非表示）
- 「反映する」で `_trendTags` に保持 → 保存時 `WardrobeItem.trendTags`
  → `toInsertMap()['trend_tags']` に入る（編集時は既存タグを維持）
- `copyWithImage` / `clearImageFields` でも trendTags を引き継ぐ

## 適用手順

```cmd
supabase db push                          （0018 適用・seed 投入）
supabase functions deploy ai-image-tagging
supabase functions deploy ai-outfit
```

トレンドの差し替えは SQL のみ（デプロイ不要）:

```sql
update public.trend_keywords set status = 'active' where normalized_keyword = 'ice_blue';
update public.trend_keywords set status = 'expired' where normalized_keyword = 'linen';
```

## 自動更新（Phase 5.35 で実装）

`update-trend-dictionary` Edge Function が AI（research→normalize の2段階）で
候補を生成し **status=candidate** として upsert する。実行履歴は
`trend_update_runs`。active 化は従来どおり管理者SQL。
詳細・Cron設定は `docs/trend_auto_update_mvp.md`。

将来構想（Phase 5.37以降）: 一定期間後の expired 化・
Google Trends / Pinterest Trends 等の利用。

## Known Issues

- トレンドの自動 active/expired 判定・管理画面は未実装
  （候補生成は Phase 5.35 で自動化済み。active 化は手動SQL運用）
- season フィルタは未使用（全 active を渡す。天気/月からの季節連動は将来）
- 既存アイテムへの一括再タグ付けはしない
- ai-provider-health はトレンド辞書の疎通を確認しない（Supabase Logs で確認）
