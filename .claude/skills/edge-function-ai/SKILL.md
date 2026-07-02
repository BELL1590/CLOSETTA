---
name: edge-function-ai
description: CLOSETTAのSupabase Edge Functionsで、AI（OpenAI/Gemini）を安全に呼び出す関数を実装するスキル。AIコーデ提案・診断・買い物前チェック・共有文生成など、サーバー側AI呼び出しを追加/修正するときに使用する。
---

# Edge Function AI Skill

Flutter から直接 AI を呼ばず、Edge Functions 側で安全に呼ぶための定型スキル。

## 既存構成

- `supabase/functions/_shared/` … cors / supabase / ai_router / prompts / limits / outfit_validation
- 各関数 `supabase/functions/<name>/index.ts` は `Deno.serve` で実装
- AIプロバイダは `_shared/ai_router.ts` の `getAiProvider()` で抽象化
  （`AI_PROVIDER=openai|gemini|mock` で切替。キー未設定は mock）

## デプロイ規約（Phase 5.16 以降）

本番は **Supabase Web Dashboard から単一ファイルで Deploy** する運用。
Dashboard デプロイ対象の関数（例: `get-weather`）は **`../_shared` を import しない**
単一ファイルで書く（共通処理は関数内に複製）。CLI デプロイ前提の関数のみ `_shared` を使ってよい。
また Flutter 側からの呼び出しは body が空になる環境があるため、
**body と URL query の両方から入力を読む**（`nullIfBlank(body ?? query)` パターン）。

## 絶対ルール

1. **AI APIキーは Edge Functions の環境変数のみ**。アプリに埋め込まない。
2. 認証ユーザーを確認する（`getAuthUser`）。未認証は 401。
3. 入力JSONを検証する。不正は 400。
4. AIコーデ等は**登録済みアイテムのみ**。出力JSONを検証し**登録外 item_id を除外**。
5. 成功時は `feature_usage_logs` に保存。AI入出力は `ai_suggestions` に保存。
6. Free/Premium の利用回数を `_shared/limits.ts` でチェック。超過は 402 +
   `{ "code":"LIMIT_REACHED", "limit_reached":true, "is_premium":bool }`。

## 実装テンプレート

```ts
import { corsHeaders, errorResponse, jsonResponse } from "../_shared/cors.ts";
import { getAuthUser, serviceClient, userClient } from "../_shared/supabase.ts";
import { getAiProvider } from "../_shared/ai_router.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return errorResponse("POSTのみ対応しています", 405);

  const user = await getAuthUser(req);
  if (!user) return errorResponse("認証が必要です", 401);

  const supabase = userClient(req); // RLS が効く
  const svc = serviceClient();      // ログ保存等

  // 1. 入力検証 → 2. 利用回数チェック → 3. データ取得 →
  // 4. プロンプト生成 → 5. AI生成 → 6. 出力検証(登録外除外) →
  // 7. ai_suggestions / feature_usage_logs 保存 → 8. 返却
  return jsonResponse({ /* ... */ });
});
```

## プロンプトの禁止事項（system instruction に含める）

- 登録済みアイテムだけを使う / 持っていない服をメイン提案しない
- ECサイト・購入リンクを出さない / 過度な購入誘導をしない
- 体型・容姿を否定しない（似合わない/太って見える 等は禁止）
- 出力は必ず指定JSON形式

## 出力検証（必須）

`_shared/outfit_validation.ts` の `validateOutfit(raw, ownedItemIds)` を使い、
パース失敗・スキーマ不一致・登録外 item_id を必ず除外してから返す。
AI不通時は手持ちアイテムからのフォールバック生成で必須要件を満たす。

## 設定・デプロイ

```bash
supabase secrets set AI_PROVIDER=openai OPENAI_API_KEY=sk-...
supabase functions deploy <name>
# JWT検証は supabase/config.toml で設定（log-event のみ verify_jwt=false）
```
