# CLOSETTA 課金運用 データモデル（OPS-5）

作成: Phase OPS-5
関連 migration: `supabase/migrations/0035_ops_billing_revenuecat.sql`

> **Ops の返金承認はストア返金実行ではない。**
> **外部手続き後も plan を手動変更せず RevenueCat 再同期で確認する。**
> **Supabase 本番適用・Edge Deploy・実ストア確認は未実施。**

---

## 0. 全体像

```text
[RevenueCat] ──Webhook──▶ revenuecat-webhook
                            │ claim_revenuecat_webhook_event()
                            │   processed → 200 duplicate（再処理しない）
                            │   retry / stale processing → 再 claim
                            ▼
                          Server API で現在状態を取得 → 正規化
                            ▼
                          apply_revenuecat_subscription()（既存・plan_source 尊重）
                            ▼
                          subscriptions / users.plan

[Ops /billing] ──▶ ops-reconcile-revenuecat-subscription
                     │ billing.reconcile + AAL2（DB が強制）
                     │ customer_ref → user をサーバー側で解決
                     ▼
                   RevenueCat 現在状態を正本として再同期
                     （previewOnly なら DB を書き換えない）

[Ops /billing/refunds] 申請 → 別管理者が承認 → ストア手続き → 完了記録
                     → 再同期して現在状態を確認（**plan は変更しない**）
```

---

## 1. revenuecat_webhook_events の拡張（§1 最優先修正）

### 直した問題

以前は event 行を先に INSERT し、**unique 違反をすべて duplicate 扱い**して
200 を返していた。そのため一時失敗（旧 `failed`）した event が再送されても
**再処理されなかった**。

### 新しい状態

```text
received / processing / retry / processed / failed_terminal
```

旧 `failed` は migration で `retry` へ移行する。

| 追加列 | 意味 |
| --- | --- |
| `attempt_count` | DB 側で加算する試行回数 |
| `last_attempt_at` | 最終試行 |
| `next_attempt_at` | 次回試行時刻（retry のとき） |
| `processing_started_at` | 処理開始（stale 判定に使う） |
| `last_error_code` | `^[a-z][a-z0-9_]{0,39}$` の**短い固定コードのみ**（CHECK） |
| `updated_at` | 更新時刻 |

**raw body / Receipt / 注文 ID / 署名を保存する列は作らない。**

### claim_revenuecat_webhook_event()

| outcome | 意味 | HTTP |
| --- | --- | --- |
| `claimed` | 処理してよい（新規 / retry / stale processing） | 処理後 200 |
| `already_processed` | 成功済み。**二重処理しない** | 200 |
| `in_progress` | 別インスタンスが処理中（stale 前） | 503 |
| `retry_later` | 次回試行時刻がまだ来ていない | 503 |
| `terminal` | 打ち切り済み | 200（再送を止める） |

- stale は `processing_started_at` から **10 分**
- Retry 間隔は 1 / 5 / 30 / 120 分、最大 6 回で `failed_terminal`
- Provider の 4xx（400 / 401 / 403 / 404）は `terminal`、5xx / 429 は `transient`

---

## 2. billing_customer_refs

| 列 | 意味 |
| --- | --- |
| `user_id` | unique。auth.users への参照 |
| `customer_ref` | unique・`^CUS-[0-9A-Z]{10}$` |

- **ランダム生成**。メールや UUID の先頭から作らない
- Ops の画面・URL ではこれを使い、**User UUID を主表示しない**
- **Flutter へは返さない**

---

## 3. billing_reconciliation_runs

| 列 | 意味 |
| --- | --- |
| `reason_code` | `manual_check` / `purchase_not_reflected` / `restore_not_reflected` / `webhook_failure` / `refund_followup` / `support_request` |
| `status` | `queued` / `processing` / `matched` / `corrected` / `no_subscription` / `retry` / `failed` |
| `idempotency_key` | 部分 unique。同じキーは同じ Run を返す |
| `preview_only` | true なら DB を書き換えない |
| `before_snapshot` / `after_snapshot` | **正規化済みの安全な値だけ** |
| `difference_codes` | 検知した不整合 |
| `provider_result_code` | `^[a-z][a-z0-9_]{0,39}$` の固定コード（CHECK） |

**Provider レスポンス全文・Receipt・注文 ID・メールを保存しない。**

### Rate Limit（DB 側）

```text
同一 Customer : 5 分に 1 回（preview は数えない）
管理者        : 1 時間 30 回
全体          : 1 日 500 回
```

---

## 4. billing_refund_requests

| 列 | 制約・意味 |
| --- | --- |
| `public_id` | unique・`^RFD-[0-9]{8}-[0-9A-Z]{6}$` |
| `reason_code` | 7 値の allowlist |
| `reason_note` | 〜500 文字（CHECK） |
| `status` | `draft` / `pending_review` / `approved` / `rejected` / `external_action_required` / `completed` / `cancelled` |
| `store` / `product_id` / `environment` | **現在の契約から引き写す**（自由入力を受け取らない） |
| `external_action_code` | `app_store_connect` / `play_console` / `revenuecat_dashboard` / `other` |
| `external_reference_masked` | `^[A-Za-z0-9*\-]{1,24}$`。**注文 ID 全文は入らない** |
| `expected_version` | **Optimistic Lock の基準値** |

### 保存しないもの

```text
金額 / 通貨 / Receipt / 注文 ID 全文 / メール / Ticket 本文 / Card 情報
```

正確な価格を持っていないため **推測して保存しない**。

### 自己承認の禁止

```sql
constraint billing_refund_no_self_approval
  check (reviewed_by is null or reviewed_by <> requested_by)
```

RPC 側でも `requested_by = auth.uid()` を明示的に弾く
（`OPS_REFUND_SELF_APPROVAL_FORBIDDEN`）。

---

## 5. billing_refund_events

`created` / `submitted` / `approved` / `rejected` / `external_action_marked` /
`completed` / `cancelled` / `reconciled`

`metadata` には理由コード・状態・件数だけを入れる。
**本文・メール・Receipt・注文 ID 全文を入れない。**

---

## 6. 契約不整合の検知（§5）

`billing_difference_codes(user_id)` が返すコード:

```text
PLAN_PREMIUM_WITHOUT_ACTIVE_SUBSCRIPTION
ACTIVE_SUBSCRIPTION_BUT_PLAN_FREE
SUBSCRIPTION_EXPIRED_BUT_PLAN_PREMIUM
REVENUECAT_SOURCE_STALE          （7 日以上同期なし）
WEBHOOK_FAILED_OR_RETRYING
PRODUCT_ID_MISSING
STORE_MISSING
ENVIRONMENT_MISMATCH             （Sandbox 契約で Premium）
PLAN_SOURCE_OVERRIDE             （admin / promo。**不整合ではない**）
```

注意:

- `plan_source = admin / promo` は Override として表示し、
  plan 判定そのものを行わない（RevenueCat 同期の対象外）
- `will_renew = false` でも期限内なら正常
- CANCELLATION で即 Free にしない
- Sandbox と Production を混同しない
- **価格・通貨を保存していないため MRR / LTV / 売上額は扱わない**

---

## 7. RLS

| テーブル | SELECT | INSERT / UPDATE / DELETE |
| --- | --- | --- |
| `billing_customer_refs` | `billing.read` | ポリシーなし |
| `billing_reconciliation_runs` | `billing.read` | ポリシーなし |
| `billing_refund_requests` | `billing.read` または `refund.request` | ポリシーなし |
| `billing_refund_events` | 同上 | ポリシーなし |

`has_admin_permission()` が「管理者 / `is_active` / Role に権限 / **AAL2**」を
一括で確認する（0028）。`authenticated` には `grant select` のみ。

---

## 8. Permission

| Permission | owner | operations_admin | support | billing | readonly |
| --- | :-: | :-: | :-: | :-: | :-: |
| billing.read | ● | ● | | ● | ● |
| billing.reconcile | ● | ● | | ● | |
| refund.request | ● | ● | ● | ● | |
| refund.approve | ● | | | ● | |
| refund.complete | ● | | | ● | |

`billing.read` / `refund.approve` は 0028 で定義済み。0035 で 3 つ追加した。

---

## 9. RPC 一覧

### 参照（authenticated へ grant・内部で Permission を確認）

```text
get_ops_billing_summary()
get_ops_billing_customers(filters)
get_ops_billing_customer(customer_ref)
get_ops_billing_webhook_events(filters)
get_ops_billing_reconciliation_runs(customer_ref, limit)
get_ops_refund_requests(filters)
get_ops_refund_request(public_id)
```

### 返金の書き込み（AAL2 + Permission + Optimistic Lock）

```text
create_ops_refund_request(...)        refund.request
submit_ops_refund_request(...)        refund.request
approve_ops_refund_request(...)       refund.approve（自己承認は拒否）
reject_ops_refund_request(...)        refund.approve（自己却下も拒否）
mark_ops_refund_external_action(...)  refund.complete
complete_ops_refund_request(...)      refund.complete
cancel_ops_refund_request(...)        refund.request
```

### service_role のみ

```text
claim_revenuecat_webhook_event / complete_revenuecat_webhook_event /
revenuecat_webhook_backoff_minutes / generate_billing_customer_ref /
ensure_billing_customer_ref / billing_require / billing_resolve_user /
billing_difference_codes / billing_customer_snapshot /
generate_refund_public_id / refund_fetch_locked / refund_apply_transition /
start_ops_reconciliation_run / complete_ops_reconciliation_run
```

すべて `set search_path = public`・`public, anon` から revoke。

**plan を引数で受け取る RPC は 1 つも作らない。**

---

## 10. 返金の状態遷移（DB で固定）

```text
draft                     → pending_review / cancelled
pending_review            → approved / rejected / cancelled
approved                  → external_action_required / cancelled
external_action_required  → completed / cancelled
rejected / completed / cancelled → 終端
```

`refund_transition_allowed(from, to)` が判定する。
表に無い遷移は `OPS_REFUND_INVALID_TRANSITION`。

**`completed` でも plan を直接変更しない。**

---

## 11. 監査 Action

```text
billing.reconcile_previewed / billing.reconcile_requested /
billing.reconcile_completed / billing.reconcile_failed /
refund.request_created / refund.request_submitted / refund.approved /
refund.rejected / refund.external_action_marked / refund.completed /
refund.cancelled
```

保存するのは customer_ref / refund public_id / reason_code /
status before-after / difference_codes / 安全な結果コード /
本文の**文字数**だけ。

**保存しない**: Receipt / 注文 ID 全文 / メール / RevenueCat 応答全文 /
Secret / JWT / Card 情報 / Store アカウント情報。

---

## 12. Error Codes

```text
OPS_BILLING_FORBIDDEN
OPS_BILLING_CUSTOMER_NOT_FOUND
OPS_BILLING_RECONCILE_RATE_LIMITED
OPS_BILLING_PROVIDER_UNAVAILABLE
OPS_BILLING_VERSION_CONFLICT
OPS_BILLING_MISMATCH
OPS_REFUND_NOT_FOUND
OPS_REFUND_INVALID_TRANSITION
OPS_REFUND_SELF_APPROVAL_FORBIDDEN
OPS_REFUND_EXTERNAL_ACTION_REQUIRED
OPS_REFUND_UNEXPECTED
```

Provider 応答・SQL・スタックトレースを画面へ出さない。
