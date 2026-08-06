# CLOSETTA リリース管理 データモデル（OPS-7）

作成: Phase OPS-7 / migration `supabase/migrations/0037_ops_release_management.sql`

> **Ops の Release 状態は、実際のストアの状態ではない。**
> Ops で「公開済み」と記録しても、ストアで公開されたことにはならない。
> **Store API 連携（App Store Connect / Google Play / Codemagic）は未実装。**
> **required は Store 公開確認 + 別管理者承認 + Build Number + Grace が必須。**
> **Supabase 本番適用・Edge Deploy・実端末更新確認は未実施。**

このファイルに **Secret・証明書・Private Key・Provisioning Profile・
Store Credential・実メールアドレスを書かないこと。**

---

## 1. 全体像

```text
[CLOSETTA Ops] ──▶ get_ops_release_* / create_ops_release / …
                    すべて security definer RPC（AAL2 + Permission + Lock + Audit）
                    **外部ストア API は 1 つも呼ばない**

  Release 台帳 ──(人が確認して記録)──▶ store_available_at
       │
       └─▶ Update Policy（required は Store 確認 + 別管理者承認 + Grace）
              │  activate_ops_update_policy()
              ▼
        rebuild_public_release_snapshot()
              │
              ▼
        public_release_snapshots（Internal / Admin ID / Commit を含まない）
              │
[Flutter] ◀── get-public-release-policy（Verify JWT OFF・Store URL は返さない）
              │
              └─▶ Build Number（整数）で判定。文字列の辞書順比較はしない
```

---

## 2. テーブル

### 2.1 `app_releases`

| 列 | 説明 |
| --- | --- |
| `public_id` | `REL-YYYYMMDD-XXXXXX`（CHECK） |
| `platform` | `android` / `ios` |
| `version_name` | SemVer 互換（CHECK） |
| `build_number` | 1 以上の整数（CHECK） |
| `channel` | `internal` / `closed_test` / `testflight` / `production` |
| `status` | 13 状態（§3） |
| `release_title` / `internal_summary` / `public_release_notes` | 文面 |
| `source_commit_sha` | **hex のみ**（`^[0-9a-f]{7,40}$`）。URL は入らない |
| `source_branch` | `^[A-Za-z0-9._/-]{1,80}$` |
| `build_provider` | allowlist（codemagic / local / xcode_cloud / github_actions / other） |
| `build_reference` | `^[A-Za-z0-9._-]{1,40}$`（URL・Log は入らない） |
| `store_submission_reference_masked` | `^[A-Za-z0-9*._-]{1,32}$` |
| `planned_at` / `submitted_at` / `approved_at` | 日時 |
| `store_available_at` | **人が確認した記録**。ストア API の値ではない |
| `rollout_started_at` / `rollout_completed_at` / `halted_at` / `superseded_at` | 日時 |
| `created_by` / `approved_by` / `store_confirmed_by` | 管理者 |
| `current_version` | Optimistic Lock のキー |

制約:

- `unique (platform, channel, build_number)` … Build 重複を許さない
- `app_releases_platform_channel_check` …
  **Android で `testflight`、iOS で `closed_test` を拒否**

**存在しない列**: 証明書 / 署名鍵 / Provisioning Profile /
Store Credential / API Token / Build Log 全文 / 任意 URL / **Store URL** /
Screenshot。

### 2.2 `app_release_versions`

追記専用。`(release_id, version)` が unique。過去 Version を上書きしない。
`snapshot` に入るのは platform / version / build / channel / status /
title / storeAvailableAt のみ。

### 2.3 `release_checklist_templates`

16 カテゴリ（`code` / `database` / `edge_functions` / `secrets` /
`authentication` / `billing` / `ads` / `push` / `ai` / `legal` /
`privacy` / `qa` / `store` / `monitoring` / `rollback` / `operations`）。

`evidence_kind` は `checkbox` / `text` / `masked_reference` / `timestamp`。
**Evidence に任意 URL・Secret・ファイル本文を保存しない。**

`applies_to_platform` が入っている項目は、その Platform の Release にだけ
展開される（例: Apple Sign-In は iOS のみ）。

### 2.4 `release_checklist_items`

`status` は `pending` / `passed` / `failed` / `not_applicable` / `waived`。

- **必須項目の `waived` は owner 限定**（RPC が Role を確認する）
- `waived` には理由が必須（CHECK + RPC）
- `evidence_reference_masked` は `^[A-Za-z0-9*._-]{1,40}$`

### 2.5 `release_approvals`

`approval_type` は `release` / `required_update_policy` / `rollout_resume`。

```sql
constraint release_approvals_no_self_approval
  check (reviewed_by is null or reviewed_by <> requested_by)
```

**自己承認を DB で禁止する。** RPC 側でも
「Release 作成者」「申請者」の両方を拒否する。

### 2.6 `app_update_policies`

| 列 | 説明 |
| --- | --- |
| `public_id` | `UPD-YYYYMMDD-XXXXXX` |
| `platform` | `android` / `ios` |
| `mode` | `none` / `recommended` / `required` |
| `minimum_build_number` | **required の判定に使う整数** |
| `recommended_build_number` | recommended の判定に使う整数 |
| `target_release_id` | 同一 platform の Release |
| `title` / `message` | 利用者へ出す文面（HTML・URL 不可） |
| `effective_at` / `expires_at` / `grace_until` | 適用時期 |
| `store_availability_confirmed` | ストア公開確認の記録 |
| `zero_grace_reason_code` | Grace 24 時間未満の固定理由 |
| `status` | 8 状態 |
| `requested_by` / `approved_by` / `activated_by` / `cancelled_by` | 管理者 |

required の必須条件を CHECK で固定:

```sql
constraint app_update_policies_required_requirements
  check (
    mode <> 'required'
    or (minimum_build_number is not null
        and target_release_id is not null
        and effective_at is not null
        and grace_until is not null)
  )
```

さらに `validate_ops_update_policy()` が次を検証する:

- 対象 Release が同一 platform
- 対象 Release が `store_approved` または `live`
- 対象 Release の `store_available_at` が入っている
- `minimum_build_number` が対象の Build を超えない
- Grace が 24 時間以上（未満なら固定理由が必須）

**Store URL の列は無い。** アプリは Platform 固定設定から解決する。

### 2.7 `app_update_policy_versions`

追記専用。`(policy_id, version)` が unique。

### 2.8 `public_release_snapshots`

公開するもの:

- `schemaVersion` / `snapshotVersion` / `generatedAt`
- Platform 別 Update Policy（active かつ有効期間内）
- Platform 別の最新 live Release
- 公開 Release Notes
- 直近 5 件の公開履歴

**公開しないもの**: Internal Summary / Checklist / Admin ID /
Approval 履歴 / Commit / Branch / Build 内部 Reference /
Store Reference / Secret / **Store URL**。

1MB 上限（`pg_column_size(payload) <= 1048576`）。

---

## 3. Release 状態遷移

```text
draft → qa → ready_for_approval → approved
→ submitted → in_review → store_approved
→ rolling_out → live → superseded
```

例外:

```text
draft / qa / ready_for_approval → cancelled
submitted / in_review → rejected
store_approved / rolling_out / live → halted
halted → rolling_out（別承認）/ cancelled / superseded
rejected → draft / cancelled
```

RPC が追加で要求すること:

- `ready_for_approval` … 必須 Checklist の完了（`failed` が 1 件でも不可）
- `approved` … **別管理者の承認**（作成者・申請者は不可）
- `submitted` … 承認済みであること
- `rolling_out` / `live` … **ストア公開確認が済んでいること**
- `halted → rolling_out` … `rollout_resume` の承認済み申請があること

**自動でストア状態を進めない。自動で必須更新を有効化しない。**

---

## 4. Permission

| 操作 | Permission |
| --- | --- |
| 閲覧 | `release.read` |
| 作成・編集・Checklist・状態記録 | `release.write` |
| 承認 | `release.approve` |
| 更新ポリシーの作成・編集・有効化 | `release.policy.write` |
| ストア公開確認 | `release.store.confirm` |

Role への割当（0028 + 0037）:

- `owner` … 全 Release 権限
- `operations_admin` … `release.read` / `release.write` / `release.store.confirm`
- `support` / `billing` / `readonly` … `release.read`

すべて AAL2 必須（`has_admin_permission()` が判定する）。

---

## 5. RLS

| テーブル | ブラウザ SELECT | 書き込み |
| --- | --- | --- |
| `app_releases` | `has_admin_permission('release.read')` | RPC のみ |
| `app_release_versions` | 同上 | RPC のみ |
| `release_checklist_templates` | 同上 | RPC のみ |
| `release_checklist_items` | 同上 | RPC のみ |
| `release_approvals` | 同上 | RPC のみ |
| `app_update_policies` | 同上 | RPC のみ |
| `app_update_policy_versions` | 同上 | RPC のみ |
| `public_release_snapshots` | 同上 | RPC のみ |

INSERT / UPDATE / DELETE のブラウザ用ポリシーは **1 つも作っていない。**

---

## 6. 主な RPC

### 6.1 参照

`get_ops_release_summary()` / `get_ops_releases(filters)` /
`get_ops_release(release_id)` / `get_ops_release_checklist(release_id)` /
`get_ops_update_policies(filters)` / `get_ops_update_policy(policy_id)`。

### 6.2 Release の書き込み

`create_ops_release(...)` / `update_ops_release(..., expected_version)` /
`set_ops_release_checklist_item(..., expected_version)` /
`request_ops_release_approval(...)` / `approve_ops_release(...)` /
`reject_ops_release(...)` / `change_ops_release_status(...)` /
`confirm_ops_release_store_availability(release_id, expected_version)`。

### 6.3 更新ポリシー

`create_ops_update_policy(...)` / `update_ops_update_policy(...)` /
`confirm_ops_update_policy_store(...)` /
`request_ops_update_policy_approval(...)` /
`approve_ops_update_policy(...)` / `activate_ops_update_policy(...)` /
`cancel_ops_update_policy(...)`。

### 6.4 公開 Snapshot

`build_public_release_payload()` / `rebuild_public_release_snapshot()` /
`get_public_release_snapshot(current_version, checksum)`（service_role のみ）。

---

## 7. Error Codes

```text
OPS_RELEASE_FORBIDDEN
OPS_RELEASE_NOT_FOUND
OPS_RELEASE_VERSION_CONFLICT
OPS_RELEASE_DUPLICATE_BUILD
OPS_RELEASE_INVALID_TRANSITION
OPS_RELEASE_CHECKLIST_INCOMPLETE
OPS_RELEASE_SELF_APPROVAL_FORBIDDEN
OPS_RELEASE_STORE_CONFIRMATION_REQUIRED
OPS_RELEASE_INVALID_PLATFORM_CHANNEL
OPS_RELEASE_INVALID_CONTENT
OPS_UPDATE_POLICY_NOT_FOUND
OPS_UPDATE_POLICY_INVALID_VERSION
OPS_UPDATE_POLICY_SELF_APPROVAL_FORBIDDEN
OPS_UPDATE_POLICY_STORE_NOT_CONFIRMED
OPS_UPDATE_POLICY_GRACE_REQUIRED
OPS_UPDATE_POLICY_ACTIVATION_FAILED
OPS_RELEASE_UNEXPECTED
```

Flutter 側:

```text
RELEASE_POLICY_UNAVAILABLE
RELEASE_POLICY_INVALID
STORE_OPEN_FAILED
```

---

## 8. 未実施

- Supabase 本番への 0037 適用
- `get-public-release-policy` の本番デプロイ
- App Store Connect / Google Play / Codemagic の API 連携（**実装しない**）
- 実端末での必須更新・任意更新の表示確認
- 自動テストの実行
