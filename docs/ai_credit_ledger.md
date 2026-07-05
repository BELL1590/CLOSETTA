# AIクレジット台帳・AI利用基盤（Phase 5.30）

AIコーデ提案を実装する前提として、AIクレジットの**消費・返却・履歴**を
安全に扱う基盤。AI本体（OpenAI/Gemini 呼び出し・画像解析）はまだ実装しない。

## 考え方

- **`credit_transactions` を「正の台帳」**として扱う（付与・消費・返却の全履歴）。
- **`user_credit_balances`** は現在残高（4バケット）の表示用キャッシュ。
  将来は台帳から再計算できる集計結果に近づける。
- クライアントは残高を**直接書けない**（0014 で owner 書き込み剥奪済み）。
  付与・消費・返却はすべて **service_role の RPC / Edge Function 経由**。

## バケットと消費順

`user_credit_balances` の実カラム（4バケット）:

```
campaign_credits / reward_credits / subscription_credits / purchased_credits
```

消費順（AI 1回 = 1クレジット・単一バケットから消費）:

```
1. campaign_credits
2. reward_credits
3. subscription_credits
4. purchased_credits
```

- 購入クレジットは将来「原則期限切れさせない」方針のため最後に消費。
- Free/Premium 付与分（campaign/subscription）は期限・上限管理の可能性があるため先に消費。

## request_id と idempotency_key

- **request_id**: クライアントが AI実行ごとに生成する UUID
  （`AiCreditService.newRequestId()`）。二重タップ・通信リトライ・
  Edge Function 再実行での重複消費を防ぐ。
- **idempotency_key**（DB台帳の二重処理防止キー）:
  - 消費: `ai_consume:{user_id}:{request_id}`
  - 返却: `ai_refund:{user_id}:{request_id}`
  - `credit_transactions (user_id, idempotency_key)` の unique index
    （0014 の `uq_credit_tx_user_idempotency`）で担保。

## credit_transactions の台帳カラム（0017 で追加）

| カラム | 用途 |
|---|---|
| `transaction_type` | `ai_consume` / `ai_refund` / `grant`（reward）等 |
| `source` | 消費時は feature（ai_outfit 等）、返却時は reason |
| `amount` | 消費 -1 / 返却 +1 |
| `balance_after` | その取引後の**総残高** |
| `request_id` | AI実行の一意ID（0017 追加） |
| `idempotency_key` | 二重処理防止（0014 追加） |
| `metadata` | `{feature, bucket, request_id}` 等（0017 追加・jsonb） |

台帳 type の例（将来拡張）:

```
free_monthly_grant / premium_renewal_grant / reward_grant / purchase_grant
ai_consume / ai_refund / admin_adjustment
```

## RPC（service_role のみ実行可）

### consume_ai_credit(p_user_id, p_request_id, p_feature) → jsonb

- 同一 request_id は二重消費しない（既存なら `alreadyProcessed: true`）。
- 残高行を `for update` でロック。総残高 < 1 なら `{ok:false, code:'INSUFFICIENT_CREDIT'}`。
- 消費順で最初の残高あるバケットを -1。`ai_consume` を台帳記録・`balance_after` 保存・
  `feature_usage_logs` にも記録。
- 成功: `{ok:true, alreadyProcessed:false, requestId, balanceAfter, bucket}`

### refund_ai_credit(p_user_id, p_request_id, p_reason) → jsonb

- 同一 request_id は二重返却しない（`alreadyRefunded: true`）。
- 対応する `ai_consume` が無ければ `{ok:false, code:'NO_CONSUME'}`（安全に no-op）。
- 消費元バケット（`metadata.bucket`）へ +1 で戻す。`ai_refund` を台帳記録。
- 成功: `{ok:true, alreadyRefunded:false, requestId, balanceAfter}`

### 権限

```sql
revoke all on function public.consume_ai_credit(uuid, text, text) from anon;
revoke all on function public.consume_ai_credit(uuid, text, text) from authenticated;
grant execute on function public.consume_ai_credit(uuid, text, text) to service_role;
-- refund_ai_credit / ai_credit_total も同様
```

## Edge Function（Verify JWT ON）

- `consume-ai-credit` / `refund-ai-credit`（単一ファイル・`_shared` import なし）
- 対象ユーザーは **JWT（Authorization）から特定**。body の `user_id` / `amount` は受け取らない。
- service_role client で RPC を呼ぶ。

### consume-ai-credit

入力 `{ "requestId": "uuid", "feature": "ai_outfit" }`

| 状況 | HTTP | body |
|---|---|---|
| 成功 | 200 | `{success:true, requestId, balanceAfter, alreadyProcessed, bucket}` |
| 残高不足 | 402 | `{success:false, code:"INSUFFICIENT_CREDIT", message:"AIクレジットが不足しています"}` |
| 未ログイン | 401 | `{error:"認証が必要です"}` |
| requestId 欠落 | 400 | `{success:false, code:"VALIDATION_ERROR"}` |
| サーバーエラー | 500 | `{success:false}` |

### refund-ai-credit

入力 `{ "requestId": "uuid", "reason": "ai_generation_failed" }`
→ `{success, requestId, balanceAfter, alreadyRefunded, code?}`（NO_CONSUME でも 200・no-op）

## Flutter 側

- `AiCreditRepository`（`lib/data/repositories/ai_credit_repository.dart`）:
  `consume({requestId, feature})` / `refund({requestId, reason})`。
  - 402 / `code=INSUFFICIENT_CREDIT` → **`InsufficientCreditError`**
    （`LimitReachedError` を継承＝既存の Paywall 誘導にそのまま乗る）。
  - mock 経路（`Env.useMock`）は `MockData` 上で同じ消費順・冪等性を再現。
- `AiCreditService`（`lib/domain/services/ai_credit_service.dart`）:
  `newRequestId()`（uuid v4）＋ consume/refund の薄いラッパ。
- 残高更新ヘルパ `invalidateAiCreditState(ProviderContainer)`:
  `creditBalanceProvider` / `usageSummaryProvider` を invalidate
  （Phase 5.27 の ProviderContainer 方式）。

### 将来の AI 実行フロー（このPhaseでは接続しない）

```
requestId = aiCreditService.newRequestId()
→ consume(requestId, feature)         // 残高不足なら InsufficientCreditError → Paywall
→ AI生成（OpenAI/Gemini・別Phase）
→ 成功: invalidateAiCreditState(container)
→ 失敗: refund(requestId, reason) → invalidateAiCreditState(container)
```

## 確認 SQL

残高:

```sql
select * from public.user_credit_balances where user_id = '<USER_ID>';
```

台帳:

```sql
select user_id, transaction_type, source, amount, balance_after,
       request_id, idempotency_key, metadata, created_at
  from public.credit_transactions
 where user_id = '<USER_ID>'
 order by created_at desc
 limit 50;
```

authenticated から RPC を直呼びできないこと（permission denied を期待）:

```sql
begin;
select set_config('request.jwt.claim.sub', '<USER_ID>', true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;
select * from public.consume_ai_credit('<USER_ID>', 'test-request-id', 'ai_outfit');
rollback;
```

## RLS / セキュリティ方針

- 課金系テーブル（`user_credit_balances` / `credit_transactions` 等）は
  本人 select のみ。書き込みは service_role（0014 維持・弱めない）。
- RPC は `security definer` かつ authenticated/anon から revoke・service_role に grant。
- Edge Function は JWT 本人から user_id を決め、amount はサーバー固定。

## Supabase 手動適用が必要なもの

```
migration: 0017_ai_credit_ledger.sql（supabase db push または SQL Editor・冪等）
functions:
  supabase functions deploy consume-ai-credit
  supabase functions deploy refund-ai-credit
  （Dashboard デプロイ時は Verify JWT ON、SUPABASE_URL /
   SUPABASE_SERVICE_ROLE_KEY の Secrets を確認）
```

## Known Issues / 将来対応

- Free 月次自動付与（AI 5回/月）・Premium 更新付与（+100/月・最大300）は未実装。
  本 Phase は既存の初期残高・mock 残高・reward 付与との整合を優先。
- 購入クレジット（20/50/120回）の販売・付与は未実装（台帳 type として将来拡張）。
- `user_credit_balances` の台帳からの完全再計算（集計ビュー化）は将来対応。
- AI本体（プロンプト・OpenAI/Gemini 呼び出し・画像解析）・Paywall 本実装・
  IAP/サブスク Webhook は別 Phase。
- クレジットの期限消化（expires_at ベースの失効）は未実装。
