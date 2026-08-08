# CLOSETTA Migration Fresh 適用レポート（OPS-HARDEN-1）

実行日: 2026-08-06
Base Commit: `4a72c7c299456a87c6b53ec29019b94d87419c91`

> **本番 / Staging Supabase へは接続していない。**
> 適用先は Docker 上のローカル Supabase（空の DB）だけ。

---

## 1. 実行環境

| 項目 | 値 |
| --- | --- |
| Supabase CLI | 2.111.0 |
| Docker | 29.3.1 |
| 実行コマンド | `supabase start` → `supabase db reset` |

`supabase start` は `edge-runtime` コンテナがサンドボックスの rlimit 制限で
起動できなかったため、**DB 関連サービスのみ**で起動した
（`-x edge-runtime,realtime,storage-api,imgproxy,studio,inbucket,logflare,vector,pgbouncer,supavisor`）。
Migration の適用そのものには影響しない。

---

## 2. 結果

```text
Applying migration 0001_initial_schema.sql ... 0038_ops_admin_management.sql
適用件数: 38 / 38
SQL Error:            0
Constraint Error:     0
Grant / Revoke Error: 0
Function Signature Error: 0
Seed Error:           0（supabase/seed.sql は無し）
```

**Fresh 適用: 成功**（空の DB へ 0001〜0038 を一度で通した）。

`supabase db reset` を修正後にもう一度実行し、再現性も確認した。

---

## 3. 適用中に見つかった問題と修正

### 3.1 `0037_ops_release_management.sql`（Fresh 適用を阻害）

```text
ERROR: argument of CHECK must be type boolean, not type text (SQLSTATE 42804)
```

原因: PostgreSQL では `~` と `||` が同じ優先順位で左結合するため、

```sql
check (version_name ~ 'A' || 'B')
```

が `(version_name ~ 'A') || 'B'` と解釈され、CHECK が text になっていた。

修正: 連結を括弧で包んだ。

```sql
check (version_name ~ ('A' || 'B'))
```

**この修正が入るまで、0037 以降は 1 度も適用できなかった。**

### 3.2 `0032` / `0033`（`supabase db lint` の error）

```text
42P10: there is no unique or exclusion constraint matching the ON CONFLICT specification
  public.post_user_ticket_message
  public.post_ops_ticket_reply
```

原因: `support_ticket_messages_client_idx` は **部分 UNIQUE index**
（`where client_message_id is not null`）だが、`ON CONFLICT` 側に
同じ述語を書いていなかった。適用は通るが **実行時に失敗する**。

修正（3 箇所）:

```sql
on conflict (ticket_id, client_message_id)
  where client_message_id is not null do nothing
```

ローカル DB で再現・修正後の動作（2 回目の INSERT が 0 行）を確認した。

他の部分 UNIQUE index（`installation_id` / `email_hash` /
`viewer_*` / `idempotency_key` / `(target_admin_user_id, change_type)` /
`review_period`）は述語が正しく書かれており、同種の問題は無い。

---

## 4. `supabase db lint`

| 修正前 | 修正後 |
| --- | --- |
| error 2 / warning 12 / warning extra 9 | **error 0** / warning 12 / warning extra 9 |

残る warning は「使っていない変数」「代入型の差」など動作に影響しないもの。

---

## 5. Migration 監査（§2）

| 確認項目 | 結果 |
| --- | --- |
| ファイル番号の重複 | なし（0001〜0038 が各 1 件） |
| 番号抜け | なし（連番） |
| ファイル名順 = 実行順 | 一致 |
| 参照する Table / Function が前段で作成済み | Fresh 適用が通ることで確認 |
| `set_updated_at()` 等の共通 Function | 0004 で定義。使用箇所はすべてそれ以降 |
| Constraint 名の重複・誤参照 | Fresh 適用が通ることで確認 |
| `revoke` / `grant` の Signature 一致 | Fresh 適用が通ることで確認 |
| `security definer` に `set search_path = public` | **237 関数すべてに付与**（未固定 0 件） |
| RLS 有効化と Policy / Grant | public スキーマの全テーブルで RLS 有効 |
| `admin_permissions` の列名 | **6 箇所すべて `permission_key`**（§6） |

---

## 6. 0037 の `permission_key` 修正の確認

```sql
insert into public.admin_permissions (permission_key, description) values
  ('release.approve',       ...),
  ('release.policy.write',  ...),
  ('release.store.confirm', ...)
on conflict (permission_key) do update
  set description = excluded.description;
```

`admin_permissions` へ INSERT している migration は
`0028` / `0032` / `0035` / `0036` / `0037` / `0038` の 6 件で、
**すべて `permission_key` を使用**している。
`key` 列を参照する箇所は 0 件。

```bash
rg -n "admin_permissions \(key|excluded\.key" supabase/migrations
# → 0 件
```

---

## 7. 冪等性の扱い

同一 DB への二重適用は行わない（migration 履歴で一度だけ適用するのが正本）。
確認したのは **空の DB へ最初から最後まで一度で適用できること**。

---

## 8. Freeze 方針

このフェーズの完了をもって `0001〜0038` を **Freeze** する。

以後の修正は原則 `0039` 以降の Correction Migration で行う。
**既に適用済みの環境が 1 つでも見つかった場合は、過去 migration を
変更せず Correction Migration を追加する。**

今回 `0032` / `0033` / `0037` を直接修正できたのは、
本番・Staging のいずれにも未適用だったため。

---

## 9. 未実施

- 本番 / Staging Supabase への適用
- Edge Function の Deploy
- Storage バケットの本番設定確認

**本番公開: BLOCKED**

---

# 追記: Phase OPS-HARDEN-2（2026-08-08）

Base Commit: `9c9a1b30cc6c579a75a7f1763b9ad431b90da392`
Branch: `claude/new-session-do2yk2`

> **本番 / Staging Supabase へは接続していない。**

## A. 実行環境の違い

OPS-HARDEN-1 は Docker 上のローカル Supabase を使ったが、
今回の環境では **Docker daemon が利用できなかった**ため、
`supabase start` / `supabase db reset` は使っていない。

代わりに、ローカル PostgreSQL 16 クラスタ（loopback 専用）へ
Supabase 相当の初期状態を作って Fresh 適用した。

| 項目 | 値 |
| --- | --- |
| PostgreSQL | 16.13 |
| supabase CLI | 2.112.0（`db lint` のみ `--db-url` で使用） |
| ハーネス | `supabase/tests/local_harness/` |

初期状態は推測で作っていない。次の実物から写している。

- `supabase/postgres` の `init-scripts/00000000000000-initial-schema.sql`
- supabase CLI 2.112.0 内蔵の `revoke-api-privileges.sql`

再現手順:

```bash
supabase/tests/local_harness/run_db_checks.sh
supabase db lint --db-url "postgresql://postgres@127.0.0.1:55432/postgres"
```

## B. 結果

```text
Applying migration 0001_initial_schema.sql ... 0039_harden_public_table_privileges.sql
適用件数: 39 / 39
SQL Error:            0
Constraint Error:     0
Grant / Revoke Error: 0
Function Signature Error: 0
```

**Fresh 適用: 成功**（空の DB へ 0001〜0039 を一度で通した）。

`supabase db lint`: **error 0**（warning 13 Function はすべて実害なしと判定。
分類の根拠は `OPS_HARDENING_PRIVILEGE_REPORT.md` §7）。

## C. Freeze の確認

```bash
git diff --stat 9c9a1b30cc6c579a75a7f1763b9ad431b90da392 HEAD -- supabase/migrations/
```

`0001〜0038` への差分は **0 件**。今回追加したのは `0039` のみ。

## D. 0039 の内容

`0039_harden_public_table_privileges.sql`

`anon` / `authenticated` から TRUNCATE / REFERENCES / TRIGGER を除去し、
将来の新規 Table へ再付与されないよう Default ACL も補正する。
テーブル・列・Policy・Function は 1 つも追加・変更していない。

適用前後の実測値は `OPS_HARDENING_PRIVILEGE_REPORT.md` §3 / §5。

## E. 本番 / Staging への適用

**未実施。** 本番未適用の migration は `0028〜0039`。
適用順と確認手順は `RELEASE_DEPLOYMENT_ORDER.md`。
