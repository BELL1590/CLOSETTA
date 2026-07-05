# 課金前セキュリティ基盤（Phase 5.28）

AIクレジット・Premium・ストア課金（Google Play Billing / Apple IAP）を実装する前に、
課金状態・クレジット・利用制限を**クライアントから改ざんできない構造**にした記録。

## Phase 5.28 で塞いだリスク

| リスク | 対策 |
|---|---|
| 課金系テーブルに owner の insert/update/delete が付与されていた（0002 の一括ループ） | 0014 で剥奪。本人は select のみ |
| `users.plan` / `users.is_premium` を本人 JWT で更新できた | BEFORE UPDATE トリガで拒否（service_role は許可） |
| リワード付与がクライアント read-modify-write（非atomic・自己付与・上限回避可能） | Edge Function `grant-reward-credit` ＋ RPC で atomic 化 |
| `setPlan` / `updatePlanMock` が本番経路に残存 | `setPlan` 削除。`updatePlanMock` は mock モード専用（非 mock は UnsupportedError） |
| Premium 判定が `plan` と `is_premium` の二重真実 | `plan == 'premium'` に一本化（is_premium は判定に使わない） |
| 上限判定が UsageLimitService / BillingLimitService に分散 | UsageLimitService + UsageLimits に一本化 |
| 退会・アカウント削除フローが未整備（ストア審査要件） | Edge Function `delete-account` ＋ Settings 2段階確認導線 |

## RLS 方針

- **クライアント（authenticated）が書けないテーブル**：
  `user_credit_balances` / `credit_transactions` / `subscriptions` / `feature_usage_logs`
  （本人 select のみ。書き込みは service_role＝Edge Functions / 将来の課金 Webhook）
- `users` は本人 update 可だが、`plan` / `is_premium` の変更は
  `trg_prevent_user_billing_fields_update` が reject する。
- その他のユーザーデータ（wardrobe_items 等）は従来どおり本人フル操作
  （`auth.uid() = user_id`）。

## reward credit の付与フロー

```text
クライアント（idempotency_key を生成して送るだけ）
→ Edge Function grant-reward-credit（Verify JWT ON）
   - 対象ユーザーは JWT から特定（body の user_id は受け取らない）
   - amount はサーバー固定（+1・期限24時間）
→ RPC public.grant_reward_credit（service_role のみ実行可）
   - 同一 idempotency_key は一度だけ処理（unique index）
   - 1日3回まで（超過は REWARD_DAILY_LIMIT → 402 LIMIT_REACHED）
   - 残高更新 + credit_transactions + feature_usage_logs を同一トランザクションで記録
```

## 退会フロー

```text
Settings「アカウントを削除」
→ 1段階目: 説明 Dialog（登録データが消える・取り消し不可）
→ 2段階目: 「削除」と入力して確認
→ Edge Function delete-account（Verify JWT ON・対象は JWT 本人のみ）
   1. Storage: wardrobe-images/{uid}/**, purchase-memo-images/{uid}/** を削除（失敗は続行）
   2. DB: analytics_events / ad_events / weather_cache を明示削除
      → public.users 削除（FK on delete cascade で子テーブルも削除）
   3. auth user 削除（最後）
→ クライアント: signOut → Router がログイン画面へ
```

将来の課金実装後は、サブスク解約はストア側で別途必要になる旨の注意文を追加すること。

## 確認SQL（authenticated ユーザーとして実行し、すべて失敗すること）

```sql
-- 1) 自分の plan を直接更新できない（トリガで reject）
update public.users set plan = 'premium' where id = auth.uid();

-- 2) クレジット残高を直接更新できない（RLS で 0 rows / 拒否）
update public.user_credit_balances
set purchased_credits = 999 where user_id = auth.uid();

-- 3) credit_transactions を直接 insert できない
insert into public.credit_transactions (user_id, transaction_type, amount)
values (auth.uid(), 'grant', 999);

-- 4) feature_usage_logs を直接 insert/delete できない
insert into public.feature_usage_logs (user_id, feature_name)
values (auth.uid(), 'hack');
delete from public.feature_usage_logs where user_id = auth.uid();

-- 5) RPC を直接呼べない（permission denied）
select public.grant_reward_credit(auth.uid(), 'test-key', 'reward_ad');
```

参照（select）は本人行のみ成功すること:

```sql
select * from public.user_credit_balances where user_id = auth.uid();
```

## デプロイ

```text
migration: 0014_billing_security_hardening.sql（Dashboard SQL Editor 可・冪等）
functions: grant-reward-credit / delete-account
  （単一ファイル・_shared import なし・Dashboard デプロイ可・Verify JWT ON）
```

## Phase 5.29 での追補

- **クライアントから `user_credit_balances` を書く経路を撤去**：
  `ensureCurrentUserProfile` が行っていた残高行の insert
  （`createCreditBalanceIfNeeded`）は 0014 の RLS で失敗し、
  新規ユーザーのログイン/サインアップ全体を落としていたため削除。
  残高行はサーバー側（`grant_reward_credit` の upsert 等）が必要時に作成し、
  行が無い間の読み取りは `CreditBalance()`（0）を返す。RLS は緩めていない。
- **管理者機能を追加**（詳細は `docs/admin_dashboard.md`）：
  `admin_users`（クライアント書き込みポリシーなし）＋ `is_admin()` RPC ＋
  `admin-dashboard-summary` Edge Function（サーバー側 admin 確認・service_role 集計）。
  課金系 RLS / trigger には変更なし。

## Known Issues / 将来対応

- `users.is_premium` 列は互換のため残置（判定には未使用）。課金実装時に削除判断。
- クレジットの消費順（campaign→reward→subscription→purchased）は **Phase 5.30 で
  実装**（`consume_ai_credit` / `refund_ai_credit` RPC・`docs/ai_credit_ledger.md`）。
  期限消化（expires_at ベースの失効）は未実装。
- ストア課金の plan 更新 Webhook（RevenueCat / RTDN / ASSN）は未実装。
- ad_events / analytics_events は分析用途のためクライアント書き込みを許容
  （課金判定には使わない）。
- 課金中ユーザーの退会時のストア解約案内は課金実装時に追加。
