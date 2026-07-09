# Trend Auto Update MVP（Phase 5.35）

`trend_keywords`（Phase 5.34B）を、AIによる**月次候補生成**で更新する。
安全性優先で、完全自動では active にしない：

```
月1回 or 手動実行
↓ AIが日本向けファッショントレンドを調査（Google Search Grounding）
↓ 服アプリ用の trend_keywords 候補に正規化（structured output）
↓ status=candidate として保存
↓ 管理者がSQLで確認して active 化（デプロイ不要で AI に反映）
```

## 構成

- Edge Function **`update-trend-dictionary`**（単一ファイル・**Verify JWT OFF**）
- 実行履歴 **`trend_update_runs`**（migration `0019_trend_auto_update.sql`・
  RLS有効・ポリシーなし＝クライアント不可視）
- `trend_keywords` に自動更新メタ（source_kind / source_query / source_urls /
  evidence_summary / evidence_count / last_seen_at / auto_batch_id）

## 認証

アプリユーザーからは呼ばない（Cron / 管理者手動のみ）。

- `x-trend-update-token` ヘッダー === Secret `TREND_UPDATE_ADMIN_TOKEN`
- 不一致・Secret未設定は **401 UNAUTHORIZED**（fail-closed）
- ログ禁止: APIキー / トークン / service_role / research全文 / URL大量出力 / 個人情報

## 2段階方針（research → normalize）

Grounding（検索付き生成）と structured output はモデル・APIバージョン差で
併用が壊れやすいため分離する：

1. **research**: `tools: [{ googleSearch: {} }]` で調査メモ（自由テキスト）を取得。
   ブランド名・芸能人名・購入誘導語・体型/医療/政治/差別語は採用しない指示
2. **normalize**: Grounding なしで `responseMimeType + responseSchema` により
   厳格JSON化（`extractJson` 耐性パースも併用）

モデル優先順位（Secret切替）:

```
research:  GEMINI_TREND_RESEARCH_MODEL → GEMINI_MODEL → gemini-2.5-flash
normalize: GEMINI_TREND_NORMALIZE_MODEL → GEMINI_MODEL → gemini-2.5-flash-lite
```

## Request body（省略時は現在年月・現在季節・limit 20）

```json
{ "mode": "candidate_only", "dryRun": false, "locale": "ja-JP",
  "targetRegion": "Japan", "period": "2026-07", "season": "summer", "limit": 20 }
```

`dryRun=true`: trend_keywords には書かず、`trend_update_runs.status='dry_run'`
の履歴と、レスポンスに `candidates` を返す。

## 検証・正規化（0018 制約に厳格）

- trendType / season / targetGender は 0018 の check 制約値のみ（不正値は**除外**）
- `normalizedKeyword` は英小文字・数字・アンダースコアへ正規化・64字まで
- score は **50〜90 に丸め**（複数根拠は高め・1ソースは低め）
- 複合キー `(normalized_keyword, trend_type, season, target_gender)` で重複排除
- sourceUrls は http(s) 文字列のみ最大5件

## 保存ルール（既存 active を壊さない）

| 既存 | 動作 |
|---|---|
| なし | `status=candidate` で insert |
| candidate | score/evidence/source/last_seen_at を更新（status維持） |
| active | **status は active のまま**。score は大きい方。メタ更新 |
| expired/rejected | 原則戻さない。`score>=85 かつ evidence_count>=3` のみ candidate へ |

## Secrets / デプロイ

```bash
supabase secrets set TREND_UPDATE_ADMIN_TOKEN=任意の長いランダム文字列
# 任意（モデル指定）
supabase secrets set GEMINI_TREND_RESEARCH_MODEL=gemini-2.5-flash
supabase secrets set GEMINI_TREND_NORMALIZE_MODEL=gemini-2.5-flash-lite

supabase db push
supabase functions deploy update-trend-dictionary   # Verify JWT: OFF
```

## 手動実行

dry run（DBに書かない）:

```bash
curl -X POST "https://YOUR_PROJECT_REF.supabase.co/functions/v1/update-trend-dictionary" \
  -H "Content-Type: application/json" \
  -H "x-trend-update-token: YOUR_TOKEN" \
  -d '{"dryRun":true,"limit":10}'
```

本実行:

```bash
curl -X POST "https://YOUR_PROJECT_REF.supabase.co/functions/v1/update-trend-dictionary" \
  -H "Content-Type: application/json" \
  -H "x-trend-update-token: YOUR_TOKEN" \
  -d '{"mode":"candidate_only","dryRun":false,"limit":20}'
```

## Cron（月1・環境ごとに手動セットアップ）

Vault secret / project url / token が環境ごとに違うため、**migration には
入れない**。Supabase 公式の pg_cron + pg_net 方式で手動設定する：

```sql
-- 実際の project url / token は Supabase Vault に保存する
select vault.create_secret('https://YOUR_PROJECT_REF.supabase.co', 'closetta_project_url');
select vault.create_secret('YOUR_TREND_UPDATE_ADMIN_TOKEN', 'trend_update_admin_token');

select cron.schedule(
  'closetta-monthly-trend-update',
  '15 3 1 * *',
  $$
  select net.http_post(
    url := (select decrypted_secret from vault.decrypted_secrets where name = 'closetta_project_url') || '/functions/v1/update-trend-dictionary',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-trend-update-token', (select decrypted_secret from vault.decrypted_secrets where name = 'trend_update_admin_token')
    ),
    body := jsonb_build_object(
      'mode', 'candidate_only', 'locale', 'ja-JP',
      'targetRegion', 'Japan', 'limit', 20
    )
  );
  $$
);
```

本番で有効化する前に、上の手動 curl（dryRun）で確認する。

## 確認・active化 SQL

```sql
-- 実行履歴
select * from trend_update_runs order by started_at desc limit 5;

-- candidate の確認
select keyword, normalized_keyword, trend_type, season, target_gender,
       score, evidence_count, evidence_summary, source_urls, last_seen_at, status
  from trend_keywords
 where status = 'candidate'
 order by score desc, last_seen_at desc nulls last;

-- 良いものだけ active 化（デプロイ不要で ai-image-tagging / ai-outfit に反映）
update trend_keywords set status = 'active', updated_at = now()
 where normalized_keyword in ('sheer_material', 'linen_shirt', 'wide_pants');

-- 低品質候補を rejected
update trend_keywords set status = 'rejected', updated_at = now()
 where normalized_keyword in ('brand_specific_example');

-- 古い candidate を掃除
update trend_keywords set status = 'expired', updated_at = now()
 where status = 'candidate' and last_seen_at < now() - interval '180 days';
```

## 既存AIへの影響

`ai-image-tagging` / `ai-outfit` は **status='active' のみ参照**（既存仕様のまま）。
今回生成された candidate はすぐには反映されず、管理者が active 化した時点で
デプロイなしに反映される。

## ログ

```
[trend-auto-update] requestId=... start period=... locale=... mode=... dryRun=...
[trend-auto-update] requestId=... research_ms=... model=...
[trend-auto-update] requestId=... normalize_ms=... model=... candidates=N candidatePreview=...
[trend-auto-update] requestId=... db_ms=... inserted=N updated=N skipped=N
[trend-auto-update] requestId=... success total_ms=...
[trend-auto-update] requestId=... failed step=... error=...   ← 失敗時
```

## Known Issues

- 完全自動 active 化は未実装（管理者SQL確認が必要）
- 管理画面は未実装
- TikTok / Instagram / ZOZOTOWN / WEAR 直接連携は未実装
- active/expired の自動入れ替えは未実装（Phase 5.37 候補）
- ユーザー行動データによる CLOSETTA 内トレンド生成は未実装（Phase 5.38 候補）
- Cron 有効化は環境ごとに手動設定
- Google Search Grounding の tools 記法（googleSearch）はモデル世代で変わる
  可能性がある。research が gemini_http_4xx で失敗する場合はモデル/記法を確認
