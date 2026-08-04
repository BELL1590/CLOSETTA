> **【Phase OPS-MIGRATE-ADMIN で撤去済み】**
> この文書が説明する Flutter アプリ内の AI プロバイダー状態画面
> （`AiProviderAdminScreen` / `/settings/admin/ai-provider`）は **削除された**。
> 管理操作は **CLOSETTA Ops Web からのみ**行う（AI 画面は後続 Phase）。
>
> Edge Function `ai-provider-health` は残っており、
> `has_admin_permission('ai.read')`（AAL2 必須）を要求する。
> Supabase Secrets の運用ルール（キーを Flutter・ログ・レスポンスへ出さない）は
> 現在も有効。
>
> 以下は当時の経緯を残す**履歴文書**であり、現在の UI 仕様ではない。

---

# AIプロバイダー設定・管理画面ステータス（Phase 5.31.3）

Gemini のモデル/APIバージョンを **Secret で切り替え可能**にし、管理画面から
現在の設定が使える状態か確認できるようにした。

背景：`ai-outfit` で `ai generation error: Error: gemini 404`（モデル/endpoint
不一致）が発生し、Flutter 側では `AI_INVALID_RESPONSE (422)` に見えていた。
実際は AIレスポンス不正ではなく **プロバイダーエラー**のため、
`AI_PROVIDER_ERROR` として分類を分けた。

## Supabase Secrets

| Secret | 必須 | 既定値 | 説明 |
|---|---|---|---|
| `GEMINI_API_KEY` | 任意 | なし | 未設定なら実AIを呼ばずモック生成（動作は継続） |
| `GEMINI_MODEL` | 任意 | `gemini-2.0-flash` | 例: `gemini-2.5-flash`。`models/` 接頭辞は自動補完 |
| `GEMINI_API_VERSION` | 任意 | `v1beta` | 例: `v1` |

設定手順（CLI）:

```cmd
supabase secrets set GEMINI_MODEL=gemini-2.0-flash
supabase secrets set GEMINI_API_VERSION=v1beta
supabase secrets set GEMINI_API_KEY=xxxxxxxx
```

Dashboard: Project Settings → Edge Functions → Secrets。

**APIキー非表示ルール（厳守）**：`GEMINI_API_KEY` は Flutter・ログ・レスポンス・
URL付きログのどこにも出さない。ログに出すのは `provider / model / apiVersion /
status / reason` のみ。

## モデル404の原因

- `GEMINI_MODEL` のモデル名がその `GEMINI_API_VERSION` で提供されていない
  （提供状況は変わる。Models API で確認する）
- モデル名の打ち間違い / 廃止されたモデル
- APIバージョン不一致（v1beta にしかないモデル等）

利用可能モデルは Google AI Studio または
`GET https://generativelanguage.googleapis.com/{ver}/models` で確認。

## ai-outfit のエラー分類（Phase 5.31.3）

| 事象 | code | reason 例 | クレジット |
|---|---|---|---|
| Gemini 400 | AI_PROVIDER_ERROR | gemini_bad_request | 返却 |
| Gemini 401/403 | AI_PROVIDER_ERROR | gemini_unauthorized / forbidden | 返却 |
| Gemini 404 | AI_PROVIDER_ERROR | gemini_404_model_not_found | 返却 |
| Gemini 429 | AI_PROVIDER_ERROR | gemini_rate_limited | 返却 |
| Gemini 5xx | AI_PROVIDER_ERROR | gemini_server_error | 返却 |
| JSON parse/schema/item_id | AI_INVALID_RESPONSE | - | 返却 |

`AI_PROVIDER_ERROR` は HTTP 502 で返る。Flutter は `AiProviderError`
（`code=AI_PROVIDER_ERROR`・reason 付き）に変換し、
「AIプロバイダーに接続できませんでした。AIクレジットは返却されました。」と案内。

Edge ログ（キーは出さない）: `requestId / provider / model / apiVersion /
geminiStatus / reason / refundAttempted / refundSucceeded`。

## ai-provider-health Edge Function

- 単一ファイル（`_shared` なし）・**Verify JWT ON**・**admin_users 確認**
  （非管理者 403 / 未ログイン 401）。
- 入力: `{ "runSmokeTest": false }`
  - false: Models API（`GET {ver}/models/{model}`）で存在と
    `supportedGenerationMethods` に `generateContent` が含まれるかを確認
  - true: 加えて軽量 `generateContent`（temperature 0 / maxOutputTokens 32 /
    "Return only this JSON: {\"ok\":true}"）を1回実行
- **画面を開いただけでは smoke test しない**（ボタン押下時のみ。コスト・レート対策）

レスポンス例（正常）:

```json
{
  "success": true, "provider": "gemini", "mode": "gemini",
  "configured": true, "apiKeyConfigured": true,
  "model": "gemini-2.0-flash", "apiVersion": "v1beta",
  "modelFound": true, "supportsGenerateContent": true,
  "smokeTestRequested": false, "smokeTestOk": null,
  "status": "available", "reason": null,
  "checkedAt": "2026-07-05T00:00:00.000Z"
}
```

未設定時: `mode="mock" / status="not_configured" /
reason="GEMINI_API_KEY is not configured"`。
モデル404時: `modelFound=false / status="unavailable" /
reason="gemini_404_model_not_found"`。

## 管理画面

- 表示場所: 設定 → 管理者メニュー → **AIプロバイダー状態**
  （`/settings/admin/ai-provider`）
- 表示条件: `adminStatusProvider == true`（admin_users・is_admin RPC）。
  一般ユーザーには完全非表示＋Edge 側でも403。
- 表示項目: Provider / Mode（Gemini・Mock）/ API Key（設定済み・未設定のみ）/
  Model / API Version / Model Check / Generate / Smoke Test（未実行・成功・失敗）/
  Last Checked / Reason
- ボタン: **[状態を確認]**（Models APIのみ）/ **[疎通テストを実行]**
  （runSmokeTest=true）

## Supabase 手動適用

```cmd
supabase functions deploy ai-outfit
supabase functions deploy ai-provider-health   （Verify JWT ON）
supabase secrets set GEMINI_MODEL=gemini-2.0-flash
supabase secrets set GEMINI_API_VERSION=v1beta
supabase secrets set GEMINI_API_KEY=xxxxxxxx
```

## 画像タグ付けモデル（Phase 5.32）

AI画像タグ付け（`ai-image-tagging`）は別モデルを優先して使う：

```
1. GEMINI_IMAGE_TAGGING_MODEL（推奨: gemini-2.5-flash-lite）
2. GEMINI_MODEL
3. gemini-2.5-flash-lite（既定）
```

確認手順：`supabase secrets list` で `GEMINI_IMAGE_TAGGING_MODEL` の有無を確認。
管理画面の[状態を確認]は `GEMINI_MODEL` のみ対象のため、タグ付けモデルの
generateContent 対応は Models API（`GET {ver}/models/{model}`）または
実機の登録フォームで確認する。詳細は `docs/ai_image_tagging_mvp.md`。

## トレンド辞書（Phase 5.34B / 5.35）

`ai-image-tagging` / `ai-outfit` は `trend_keywords`（status=active）を
プロンプトに注入する。Supabase Logs の `[trend-dictionary] feature=... active_count=N`
で参照状況を確認できる（管理画面のヘルスチェック対象外）。
運用・差し替えは `docs/trend_dictionary_mvp.md` 参照。

月次候補生成は `update-trend-dictionary`（Phase 5.35）。関連 Secrets:
`TREND_UPDATE_ADMIN_TOKEN`（必須・呼び出し認証）/
`GEMINI_TREND_RESEARCH_MODEL` / `GEMINI_TREND_NORMALIZE_MODEL`（任意）。
実行ログは `[trend-auto-update]`、履歴は `trend_update_runs`。
詳細は `docs/trend_auto_update_mvp.md`。

## Known Issues

- 表示条件は admin_users ベース（指示書の kDebugMode/email 案より厳格な既存基盤を採用）。
- 利用可能モデルの一覧表示（models 列挙）は未実装（単一モデルのチェックのみ）。
- ai-outfit と ai-provider-health の Gemini 設定読み取りは同一ロジックだが
  単一ファイル方針のため重複コード（変更時は両方更新）。
- Gemini 応答が JSON でない場合の再試行（リトライ）は未実装。
