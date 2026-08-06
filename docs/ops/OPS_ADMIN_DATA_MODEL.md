# CLOSETTA 管理者アクセス管理 データモデル（OPS-8）

作成: Phase OPS-8 / migration `supabase/migrations/0038_ops_admin_management.sql`

> **管理者の無効化と Auth User の削除は別のもの。**
> 管理者権限を剥奪しても、その人の CLOSETTA アカウント（一般利用者としての
> データ）は削除しない。アカウント削除は利用者本人の操作。
>
> **Access Token が残っていても、DB 側の `is_active` 判定で即座に遮断される。**
> 管理系 RPC / RLS はすべて `has_admin_permission()` を通り、
> そこで `admin_users.is_active` を毎回確認する。
>
> **MFA Factor を `auth.mfa_factors` から直接 DELETE しない。**
> サーバー専用の Auth Admin API（Edge Function）だけが削除する。
>
> **管理者招待メールの実送信・Auth Ban・MFA 復旧は本番未確認。**

このファイルに **service_role / Full Email / Invite Token / JWT /
MFA Secret / Factor ID / 実メールアドレスを書かないこと。**

---

## 1. 全体像

```text
[CLOSETTA Ops (Browser)]
   │  参照: get_ops_admin* / get_ops_permission_matrix /
   │        get_ops_access_review* （security definer RPC）
   │  変更: functions.invoke(...)  ← **Auth Admin API は 1 つも呼ばない**
   ▼
[Edge Function (service_role)]
   invite-ops-admin / resend-ops-admin-invite / cancel-ops-admin-invite /
   disable-ops-admin / reactivate-ops-admin /
   request-ops-admin-mfa-reset / execute-ops-admin-mfa-reset
   │
   ├─▶ Supabase Auth Admin API（招待メール / ban_duration / MFA Factor 削除）
   └─▶ public.* の RPC（台帳の更新・Audit・Security Event）

[Postgres]
   admin_users（拡張）/ admin_invitations / admin_change_requests /
   admin_security_events / admin_access_reviews / admin_access_review_items
```

**Browser → Auth Admin API の線は存在しない。**
`ops/src/` に `supabase.auth.admin.*` は 1 箇所も無い。

---

## 2. テーブル

### 2.1 `admin_users`（0028 の既存テーブルを拡張）

既存列（`user_id` / `role` / `is_active` / `display_name` …）はそのまま。
OPS-8 で追加した列だけを示す。

| 列 | 説明 |
| --- | --- |
| `access_version` | 楽観ロック兼「権限が変わった回数」。Role 変更・無効化・再有効化で加算 |
| `role_changed_at` / `role_changed_by` | 最後の Role 変更 |
| `disabled_at` / `disabled_by` / `disabled_reason_code` | 無効化の記録（理由は 8 種の allowlist） |
| `reactivated_at` / `reactivated_by` | 再有効化の記録 |
| `last_ops_seen_at` | 最後に Ops を開いた時刻の**目安**。オンライン中を意味しない |
| `last_aal2_seen_at` | 最後に AAL2 を通した時刻 |
| `last_route_category` | 粗いカテゴリのみ（11 種の allowlist）。**Full URL / Query / 内部 ID は入らない** |
| `last_access_reviewed_at` | アクセスレビューで確認された時刻 |
| `invitation_id` | 招待からの紐付け（Masked Email の参照元） |
| `auth_ban_state` | `none` / `banned` / `ban_failed` / `unban_failed` |
| `auth_ban_attempted_at` | Auth Ban を試みた時刻 |
| `mfa_verified` / `mfa_verified_at` | **MFA を通した事実だけ。Factor ID / Secret は保存しない** |

**保存しない（列を作らない）**: Email / Password / JWT / Session Token /
MFA Secret / Factor ID / IP / User Agent 全文 / Device Fingerprint。

### 2.2 `admin_invitations`

**Full Email も Invite Token も招待 URL も保存しない。**
保持するのは SHA-256 の Email Hash と Masked Email だけ。

| 列 | 説明 |
| --- | --- |
| `public_id` | `ADM-INV-YYYYMMDD-XXXXXX`（CHECK） |
| `email_hash` | SHA-256 の hex 64 文字（CHECK）。重複検知に使う |
| `email_masked` | `a***@e***.com` 形式。**`*` を含むこと**が CHECK |
| `requested_role` | `operations_admin` / `support` / `billing` / `readonly`。**`owner` は入らない** |
| `display_name` | 40 文字まで |
| `status` | `draft` / `sending` / `invited` / `accepted` / `expired` / `cancelled` / `failed` |
| `send_count` | 0〜5（CHECK）。再送は 15 分に 1 回 |
| `last_sent_at` / `expires_at` | 日時 |
| `failure_code` | 短いコードのみ。**Provider 応答全文は入れない** |
| `current_version` | 楽観ロック |

未完了（`draft` / `sending` / `invited`）の `email_hash` には部分 UNIQUE
インデックスを張り、**同じ宛先の二重招待を防ぐ**。

### 2.3 `admin_change_requests`（二者承認）

| 列 | 説明 |
| --- | --- |
| `public_id` | `ADM-CHG-YYYYMMDD-XXXXXX` |
| `target_admin_user_id` | 対象 |
| `change_type` | `promote_to_owner` / `demote_owner` / `reactivate_admin` / `mfa_factor_reset` / `rollout_owner_recovery` |
| `before_snapshot` / `after_snapshot` | Role / Active / MFA の要約のみ |
| `reason_code` / `reason_note` | 300 文字まで。`assert_no_sensitive_text()` を通す |
| `status` | `pending` / `approved` / `rejected` / `expired` / `cancelled` / `executed` / `failed` |
| `requested_by` / `reviewed_by` | **CHECK: `reviewed_by <> requested_by`** |
| `current_version` | 楽観ロック |

- **CHECK: `target_admin_user_id <> requested_by`**（対象本人は申請できない）
- 同一 `(target_admin_user_id, change_type)` の `pending` は 1 件だけ（部分 UNIQUE）

### 2.4 `admin_security_events`

| 列 | 説明 |
| --- | --- |
| `event_type` | 招待 / Role 変更 / 無効化 / Ban / MFA / レビューの結果 |
| `result_status` | `success` / `failed` など |
| `reason_code` | 短いコード |
| `safe_metadata` | `pg_column_size <= 2048`。**キー名を検査して機微なものを拒否** |

`record_admin_security_event()` は次のキーを含む metadata を拒否する:
`email` / `token` / `jwt` / `secret` / `factorid` / `factor_id` /
`password` / `accesstoken` / `refreshtoken` / `ip` / `useragent` / `user_agent`。

### 2.5 `admin_access_reviews` / `admin_access_review_items`

| 列 | 説明 |
| --- | --- |
| `public_id` | `ADM-REV-YYYYMMDD-XXXXXX` |
| `review_period` | `YYYY-QN`（CHECK） |
| `status` | `draft` / `in_progress` / `pending_approval` / `completed` / `cancelled` / `overdue` |
| `created_by` / `submitted_by` / `approved_by` | **CHECK: `approved_by <> created_by`**（作成者は最終承認できない） |
| items.`decision` | `retain` / `change_role` / `disable` / `needs_followup` |
| items.`proposed_role` | `change_role` のときだけ入る |

`(review_id, admin_user_id)` は UNIQUE。
**レビューは判断を記録するだけで、Role 変更・無効化は実行しない。**

---

## 3. Permission

| Permission | 付与 Role |
| --- | --- |
| `admin.read` | owner / operations_admin |
| `admin.manage` | owner のみ（0028 から変更なし） |
| `admin.access_review` | owner |

`has_admin_permission()`（0028）は毎回
**管理者であること + `is_active` + Role→Permission + `aal = aal2`** を確認する。
つまり `is_active = false` にした瞬間から、
既存の Access Token を持っていても管理操作は通らない。

---

## 4. 主な RPC

| 関数 | 用途 |
| --- | --- |
| `get_ops_admin_overview()` | 概要。権限が無い項目は **null**（0 ではない） |
| `get_ops_admins()` / `get_ops_admin(uuid)` | 一覧 / 詳細。Masked Email のみ |
| `get_ops_admin_invitations(text)` | 招待一覧 |
| `get_ops_permission_matrix()` | **`readOnly: true` を返す。書き込み RPC は存在しない** |
| `get_ops_admin_security_events(int)` | セキュリティ履歴 |
| `record_ops_admin_activity(text)` | 最終利用の記録（5 分に 1 回へ throttle） |
| `preview_ops_admin_role_change()` / `execute_ops_admin_role_change()` | Role 変更（**owner が絡む変更は通らない**） |
| `request_ops_admin_change()` / `approve_ops_admin_change()` / `reject_ops_admin_change()` | 二者承認 |
| `execute_ops_admin_owner_change()` | 承認済みの owner 昇格 / 降格 |
| `disable_ops_admin()` | **DB を先に確定**。`is_active = false` |
| `record_ops_admin_auth_ban()` | Ban の結果だけ記録。**`is_active` に触れない** |
| `reactivate_ops_admin()` | 承認済み申請が必須 |
| `begin_ops_admin_mfa_reset()` / `complete_ops_admin_mfa_reset()` | **Factor ID を受け取らない。件数だけ** |
| `create/set/submit/approve_ops_access_review*` | アクセスレビュー |

すべて `security definer` + `set search_path = public` +
`revoke all ... from public, anon` + `authenticated` への明示 grant。

---

## 5. RLS

新規 5 テーブルはすべて RLS を有効化し、**SELECT だけ**を許可する。

| テーブル | SELECT 条件 |
| --- | --- |
| `admin_invitations` | `has_admin_permission('admin.manage')` |
| `admin_change_requests` | `has_admin_permission('admin.manage')` |
| `admin_security_events` | `has_admin_permission('admin.manage')` |
| `admin_access_reviews` | `has_admin_permission('admin.read')` |
| `admin_access_review_items` | `has_admin_permission('admin.read')` |

INSERT / UPDATE / DELETE のポリシーは作らない。
書き込みは security definer RPC と Edge Function だけ。
既存テーブルの RLS は弱めていない。

---

## 6. 未確認（コードでは完了にできない）

- Supabase Auth の SMTP 設定と**招待メールの実送信**
- `ban_duration` による**実ログイン禁止**の動作
- **実 MFA Factor 削除**による復旧
- 初回オーナー 2 人目の投入（`OPS_ADMIN_BOOTSTRAP_OWNER_RUNBOOK.md`）
- 四半期アクセスレビューの運用開始
