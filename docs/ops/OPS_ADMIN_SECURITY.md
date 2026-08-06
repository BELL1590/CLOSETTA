# CLOSETTA 管理者アクセス管理 セキュリティ方針（OPS-8）

対象: `supabase/migrations/0038_ops_admin_management.sql` /
`supabase/functions/{invite,resend,cancel,disable,reactivate,request-…,execute-…}-ops-admin*` /
`ops/src/features/admins/`

このファイルに **service_role / Full Email / Invite Token / JWT /
MFA Secret / Factor ID / 実メールアドレス・実 URL を書かないこと。**

---

## 1. 絶対に守る境界

### 1.1 Browser から Auth Admin API を呼ばない

管理者招待・Auth Ban・MFA Factor 削除は、
**service_role を持つ Edge Function だけ**が実行する。

- `ops/src/` に `supabase.auth.admin.` は **0 件**
- Ops の Browser Bundle に service_role は **0 件**
- Ops の `.env` に入るのは `VITE_SUPABASE_ANON_KEY` だけ

Browser 側の書き込みはすべて `supabase.functions.invoke(...)` か
security definer RPC を経由する。

### 1.2 保存しないもの

DB・Ops・Audit のいずれにも保存しない。**列そのものを作らない。**

- service_role / API Key
- Full Email（保持するのは SHA-256 Hash と Masked のみ）
- Invite Token / 招待 URL
- JWT / Access Token / Refresh Token
- MFA Secret / Factor ID
- Password
- IP / User Agent 全文
- Provider 応答全文

`assert_no_sensitive_text()`（0028）と
`record_admin_security_event()` のキー検査で、
自由入力や metadata から機微情報が入り込むのを防ぐ。

### 1.3 管理者権限の剥奪で Auth User を削除しない

**管理者無効化 ≠ CLOSETTA アカウント削除。**

対象の方が一般利用者として CLOSETTA を使っている場合、
そのクローゼット・着用記録・購入予定メモはそのまま残る。
アカウント削除は利用者本人の操作であり、Ops からは行わない。

Edge Function は `auth.admin.deleteUser` を呼ばない。
`cancel-ops-admin-invite` も、招待の取消で Auth User を消さない。

### 1.4 MFA Factor を直接 SQL で消さない

`auth.mfa_factors` に対する `DELETE` / `UPDATE` は 1 箇所も無い。
`execute-ops-admin-mfa-reset` が
`auth.admin.mfa.listFactors` → `auth.admin.mfa.deleteFactor` を使う。
DB へ返すのは**削除できた件数だけ**で、Factor ID は返さない・保存しない。

`auth.sessions` を直接 UPDATE することもしない。

---

## 2. 即時遮断の設計

緊急無効化は **必ずこの順**で行う。

1. `disable_ops_admin()` で `admin_users.is_active = false` を確定し、
   `access_version` を加算する（**DB が先**）
2. そのあと Auth Admin API の `ban_duration` を実行する

理由:

- 管理系 RPC と RLS はすべて `has_admin_permission()` を通る
- `has_admin_permission()` は毎回 `is_active` を確認する
- したがって、**発行済みの Access Token が残っていても、
  1 の時点から管理操作は拒否される**
- Auth Ban は「新しいログインを止める」ための追加措置

**Auth Ban が失敗しても、管理者権限を Active へ戻さない。**
`record_ops_admin_auth_ban()` は `auth_ban_state` を
`ban_failed` にするだけで、`is_active` に一切触れない。
Ops には `OPS_ADMIN_AUTH_BAN_FAILED` を警告として出し、
「管理権限は無効のまま」と明示する。

再有効化は逆順。**先に Unban し、失敗したら DB を有効へ戻さない。**

---

## 3. Owner 保護

- **最後の Active Owner は無効化できない**（`disable_ops_admin`）
- **最後の Active Owner は降格できない**（`preview` / `request` / `execute`）
- 判定は `count_active_owners()` を行ロック下で評価する
- Ops でも `isLastActiveOwner` を出してボタンを止めるが、
  **最終判定は DB 側**

初回の 2 人目 Owner は Ops からは作れない。
`OPS_ADMIN_BOOTSTRAP_OWNER_RUNBOOK.md` の手順で用意する。

---

## 4. 二者承認（自己承認の禁止）

次の操作は、**申請者とは別の管理者**による承認が必須。

| 操作 | change_type |
| --- | --- |
| Owner へ昇格 | `promote_to_owner` |
| Owner から降格 | `demote_owner` |
| 再有効化 | `reactivate_admin` |
| MFA 復旧 | `mfa_factor_reset` |

多層で禁止している。

1. テーブル CHECK: `reviewed_by <> requested_by`
2. テーブル CHECK: `target_admin_user_id <> requested_by`
3. `approve_ops_admin_change()` が申請者本人・対象本人を拒否
4. Ops は `isOwnRequest` のとき**承認ボタンを描画しない**

アクセスレビューも同様で、`approved_by <> created_by` を
CHECK と RPC の両方で強制する。

---

## 5. 招待の安全性

- **owner を直接招待できない**。`requested_role` の CHECK と
  Edge Function の allowlist の両方で拒否する
- 再送は **15 分に 1 回・最大 5 回**。
  判定は `claim_ops_admin_invite_resend()`（DB 側）で行う
- 未完了の招待は `email_hash` の部分 UNIQUE で二重作成を防ぐ
- Auth 側に既にユーザーが居た場合（422）は
  `listUsers` で突き合わせるだけで、**新しいユーザーを作らない**
- Ops へ返すのは `publicId` と Masked Email だけ。
  **招待 URL も Token も返さない**

---

## 6. Permission Matrix は読み取り専用

`get_ops_permission_matrix()` は `readOnly: true` を返し、
**対応する書き込み RPC は存在しない。**
Ops の `/settings/permissions` にもチェックボックスや保存ボタンを置かない。
権限割当を変えるときは migration（`admin_role_permissions`）で行う。

---

## 7. AAL2 / RBAC

- `has_admin_permission()` は `auth.jwt() ->> 'aal' = 'aal2'` を要求する
- `get_current_admin_context()` は AAL2 未達なら permissions を空で返す
- したがって **AAL1 のセッションでは、管理者であっても
  この Phase の RPC はすべて拒否される**
- Ops の Route Guard は補助であり、隠すことをセキュリティにしない

---

## 8. 監査

`log_admin_audit()` に記録するのは要約だけ。

保存する: Invitation public_id / Masked Email / Role before・after /
Active before・after / Reason Code / Factor 件数 / Result Code /
Review public_id。

保存しない: Full Email / Token / JWT / Factor ID / MFA Secret /
Provider 応答全文 / IP / User Agent / Password。

`admin_audit_logs.actor_user_id` は NOT NULL のため、
Edge Function からの記録も「誰が操作したか」を必ず持つ。

---

## 9. 本番未確認（この Phase では検証していない）

- 招待メールの実送信（Supabase Auth の SMTP 設定が必要）
- `ban_duration` による実ログイン禁止
- 実 MFA Factor の削除と再登録
- 二者承認を実管理者 2 名で通す運用

**本番公開は BLOCKED。**
