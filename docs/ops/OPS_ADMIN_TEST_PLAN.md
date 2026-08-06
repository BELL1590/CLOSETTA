# CLOSETTA 管理者アクセス管理 テスト計画（OPS-8）

> **この Phase では自動テストを実行していない。**
> テストコードは追加・更新したが、`flutter test` / `npm test` は未実施。
> Supabase 本番反映・招待メール実送信・Auth Ban・実 MFA 復旧も未実施。

対象:

- `test/admin_management_guardrail_test.dart`（Dart 側のソース検査）
- `ops/tests/adminContent.test.ts`（Ops 側のソース検査）

どちらも**ソースを読んで禁止事項が入っていないことを確かめる**方式。
実 DB / 実 Auth へは接続しない。

---

## 1. Backend（migration / Edge Function）

| # | 確認 | 期待 |
| --- | --- | --- |
| B-01 | service_role 非露出 | `ops/src/` に `service_role` / `SERVICE_ROLE` が 0 件 |
| B-02 | Browser から `auth.users` を読まない | `ops/src/` に `from('auth.` / `auth.users` が 0 件 |
| B-03 | Full Email 非保存 | `admin_invitations` に email 全文の列が無い（`email_hash` / `email_masked` のみ） |
| B-04 | Invite Token 非保存 | migration・Edge Function に token / invite_url を保存する箇所が無い |
| B-05 | owner 直接招待の拒否 | `requested_role` の CHECK に `owner` が無い。Edge Function の allowlist にも無い |
| B-06 | 招待の Rate Limit | `claim_ops_admin_invite_resend` が 15 分 / 5 回で拒否 |
| B-07 | Role allowlist | `execute_ops_admin_role_change` は owner を受け付けない |
| B-08 | 自分の Role 変更の拒否 | `OPS_ADMIN_SELF_CHANGE_FORBIDDEN` |
| B-09 | 自分の無効化の拒否 | `disable_ops_admin` が自己を拒否 |
| B-10 | 最終 Owner 保護 | `count_active_owners() <= 1` で無効化・降格を拒否 |
| B-11 | Owner の自己承認拒否 | CHECK `reviewed_by <> requested_by` + RPC の判定 |
| B-12 | 再有効化の二者承認 | `reactivate_ops_admin` が承認済み申請を要求 |
| B-13 | MFA 復旧の二者承認 | `complete_ops_admin_mfa_reset` が承認済み申請を要求 |
| B-14 | MFA Factor の直接 DELETE なし | migration・Edge Function に `auth.mfa_factors` への DELETE が 0 件 |
| B-15 | DB 無効化が Auth Ban より先 | `disable-ops-admin/index.ts` で `disable_ops_admin` の呼び出しが `updateUserById` より前 |
| B-16 | Ban 失敗でも `is_active = false` 維持 | `record_ops_admin_auth_ban` が `is_active` を更新しない |
| B-17 | RLS / AAL2 / Permission | 新規 5 テーブルが RLS 有効 + SELECT のみ。`has_admin_permission` 経由 |
| B-18 | 楽観ロック | `admin_fetch_locked` が version 不一致で `40001` |
| B-19 | 監査の秘密情報拒否 | `record_admin_security_event` が禁止キーを拒否。`assert_no_sensitive_text` を通す |

---

## 2. Ops（React）

| # | 確認 | 期待 |
| --- | --- | --- |
| O-01 | Route Guard | `/settings*` が `admin.read` / `admin.manage` / `admin.access_review` でガードされる |
| O-02 | 閲覧と変更の分離 | 招待・セキュリティ履歴は `admin.manage` |
| O-03 | Masked Email | `safeMaskedEmail` が `*` を含まない値を `-` にする |
| O-04 | Permission Matrix 読み取り専用 | `PermissionMatrixPage` に input / checkbox / 保存ボタンが無い |
| O-05 | 招待 | owner が選択肢に無い。再送・取消の状態判定 |
| O-06 | Role 変更 | owner が絡むときは申請ボタンだけを出す |
| O-07 | 無効化 | 確認入力 `無効化`。自己・最終 Owner で無効 |
| O-08 | 再有効化 | 確認入力 `再有効化`。承認済み申請が無いと実行ボタンを出さない |
| O-09 | MFA 復旧 | 確認入力 `MFA復旧`。承認前は削除ボタンを出さない |
| O-10 | Access Review | 未判断があると提出できない。作成者に承認ボタンを出さない |
| O-11 | 取得失敗時に 0 を出さない | `metricText(null)` が `-` |
| O-12 | Token / Factor ID / Full Email 非表示 | 該当の識別子を描画する箇所が無い |

---

## 3. Auth Integration source guard

| # | 確認 | 期待 |
| --- | --- | --- |
| A-01 | Auth Admin API は Edge Function のみ | `auth.admin.` は `supabase/functions/` にだけ現れる |
| A-02 | service_role は Browser Bundle 0 件 | `ops/src/` に 0 件 |
| A-03 | `auth.sessions` の直接更新なし | 全リポジトリで 0 件 |
| A-04 | `auth.mfa_factors` の直接 DELETE なし | 全リポジトリで 0 件 |
| A-05 | Auth User の削除なし | `deleteUser` が 0 件 |

---

## 4. 手動確認（本番反映後に行う・未実施）

1. 招待メールが届き、受諾で `accepted` になる
2. 15 分以内の再送が拒否される
3. 無効化した管理者の既存タブから RPC が拒否される（**Access Token が残っていても**）
4. ログイン禁止で再ログインできない
5. Ban に失敗させたとき、`is_active` が false のままである
6. MFA 削除後、対象が再登録でき、二者承認を経て再有効化できる
7. 最終 Owner を無効化・降格しようとして拒否される
8. 自分が申請した内容を自分で承認できない

---

## 5. 現状

- 自動テスト: **未実施**
- Supabase 本番反映: **未実施**
- Edge Function 本番デプロイ: **未実施**
- 実管理者操作（招待メール / Auth Ban / MFA 復旧）: **未確認**
- 本番公開: **BLOCKED**
