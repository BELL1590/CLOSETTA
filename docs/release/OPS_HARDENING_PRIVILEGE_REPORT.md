# CLOSETTA DB 権限 Hardening レポート（OPS-HARDEN-2）

実行日: 2026-08-08
Branch: `claude/new-session-do2yk2`
Base Commit: `9c9a1b30cc6c579a75a7f1763b9ad431b90da392`

> **本番 / Staging Supabase へは接続していない。**
> 測定・適用先はローカル PostgreSQL 16 の一時クラスタ（loopback 専用）だけ。

---

## 1. 目的

OPS-HARDEN-1 で Known Issue として残した、legacy table に対する
`anon` / `authenticated` の **TRUNCATE / REFERENCES / TRIGGER** を除去する。

同時に、**将来作られる Table へ同じ権限が再付与されない**よう
Default Privileges も監査・補正する。

新機能は追加していない。`0001〜0038` は Freeze したまま 1 文字も変更していない。

---

## 2. 測定環境

Docker daemon が使えない環境だったため、`supabase start` / `supabase db reset`
は使わず、**ローカル PostgreSQL 16 クラスタへ同等の初期状態を作って**測定した。

| 項目 | 値 |
| --- | --- |
| PostgreSQL | 16.13 |
| supabase CLI | 2.112.0（`db lint` を `--db-url` で使用） |
| ハーネス | `supabase/tests/local_harness/` |
| 接続先 | `postgresql://postgres@127.0.0.1:55432/postgres` |

初期状態は推測で作っていない。次の 2 つの**実物**から写した。

- `supabase/postgres` の
  `migrations/db/init-scripts/00000000000000-initial-schema.sql`
  → `alter default privileges in schema public grant all on tables to
  postgres, anon, authenticated, service_role;`
- supabase CLI 2.112.0 に埋め込まれた `revoke-api-privileges.sql`
  → `alter default privileges for role postgres in schema public ...`
  （Default ACL の Owner Role が `postgres` である根拠）

`supabase db lint` は `plpgsql_check` を必要とするため
`postgresql-16-plpgsql-check` 2.7.2 を入れて実行した。

---

## 3. ACL 監査（0039 適用前）

`public` schema の実測値。「約 30 テーブル」という概数は使わず実数で扱った。

```sql
select n.nspname, c.relname, r.rolname as owner_name, c.relacl
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
join pg_roles r on r.oid = c.relowner
where n.nspname = 'public' and c.relkind in ('r','p');
```

| 項目 | 実測値 |
| --- | --- |
| public の Table（`relkind in ('r','p')`） | **79** |
| public の View | 1（`item_wear_stats`） |
| Table の Owner Role | **`postgres` のみ**（1 種類） |
| public の Function | 231 |

### 3.1 `anon` / `authenticated` の権限（Before）

```sql
select grantee, privilege_type, count(*)
from information_schema.table_privileges
where table_schema = 'public' and grantee in ('anon','authenticated')
group by 1,2;
```

| grantee | SELECT | INSERT | UPDATE | DELETE | TRUNCATE | REFERENCES | TRIGGER |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `anon` | 33 | 33 | 33 | 33 | **33** | **33** | **33** |
| `authenticated` | 72 | 33 | 33 | 33 | **33** | **33** | **33** |

余分な権限が付いていた 33 relation は、`0001〜0030` で作られた legacy
（32 Table + View `item_wear_stats` 1 件）。
`0031` 以降の Table は migration 側で `revoke all` → 必要分だけ `grant` して
いるため、最初から該当しない。

### 3.2 Default Privileges（Before）

```sql
select pg_get_userbyid(d.defaclrole) as owner_role, d.defaclobjtype, d.defaclacl
from pg_default_acl d
join pg_namespace n on n.oid = d.defaclnamespace
where n.nspname = 'public';
```

| owner_role | objtype | anon / authenticated への ACL |
| --- | --- | --- |
| `postgres` | `r`(table) | `arwdDxt` ← **D / x / t を含む** |
| `supabase_admin` | `r`(table) | `arwdDxt` |

`D` = TRUNCATE / `x` = REFERENCES / `t` = TRIGGER。

**これが原因。** legacy table は個別 GRANT ではなく、この Default ACL 経由で
`ALL` を受け取っていた。

---

## 4. Migration 0039

`supabase/migrations/0039_harden_public_table_privileges.sql`

### 4.1 既存 Table

```sql
revoke truncate, references, trigger
  on all tables in schema public
  from anon, authenticated;
```

`SELECT / INSERT / UPDATE / DELETE` には触れていない。
`service_role` にも触れていない。

### 4.2 Default Privileges

Owner Role を**決め打ちしていない**。migration 実行時に `pg_default_acl` と
`pg_class` を読み、次の両方を満たす Role にだけ `alter default privileges` を発行する。

- (a) 実際に `public` schema の Table を所有している Role
      = 今後 migration で Table を作る Role
- (b) `anon` / `authenticated` へ D / x / t を与えている Default ACL を持つ Role

この (a) の条件により、`public` に Table を作らない `supabase_admin` の
Default ACL には触れない（Supabase 管理領域を壊さない）。

ローカル実測では対象は **`postgres` の 1 件**で、適用時に
`NOTICE: 0039: default privileges hardened for role postgres` が出た。

権限不足で ALTER できない場合は `WARNING` を出して継続する。
migration 全体は失敗させないが、黙って握りつぶしもしない。

### 4.3 冪等性

同じ DB へ 3 回連続で適用して結果が変わらないことを確認した。

---

## 5. 0039 適用後（After）

| grantee | SELECT | INSERT | UPDATE | DELETE | TRUNCATE | REFERENCES | TRIGGER |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `anon` | 33 | 33 | 33 | 33 | **0** | **0** | **0** |
| `authenticated` | 72 | 33 | 33 | 33 | **0** | **0** | **0** |

`SELECT / INSERT / UPDATE / DELETE` は **1 件も減っていない**。
「全部 REVOKE して RLS だけに任せる」変更はしていない。

### 5.1 `service_role`（変更なし）

| privilege | Before | After |
| --- | --- | --- |
| SELECT / INSERT / UPDATE / DELETE / TRUNCATE / REFERENCES / TRIGGER | 各 80 | 各 80 |

### 5.2 Default ACL（After）

| owner_role | anon / authenticated への ACL |
| --- | --- |
| `postgres` | `arwd`（**D / x / t が消えた**） |
| `supabase_admin` | `arwdDxt`（意図的に非対象・public に Table を作らない） |

### 5.3 新規 Table での再発確認

0039 適用後に `postgres` として新しい Table を作り、
`anon` / `authenticated` に D / x / t が付かないことを実測した。
この確認は権限回帰テストにも組み込んである。

---

## 6. 権限回帰テスト

`supabase/tests/local_harness/privilege_regression_test.sql`

Catalog を読むだけでなく、**実際に `set role` して実行**する。
migration の文字列検索では合格にしない。失敗時は exception で落ちる。skip は無い。

| 検証 | 結果 |
| --- | --- |
| `anon` TRUNCATE / REFERENCES / TRIGGER | 各 0 |
| `authenticated` TRUNCATE / REFERENCES / TRIGGER | 各 0 |
| Table を作る Role の Default ACL が D / x / t を配らない | 0 件 |
| 新規 Table に D / x / t が付かない（実際に作って確認） | PASS |
| RLS が有効でない public Table | 0 件（79 / 79 有効） |
| 管理 / Ops Table 46 件への `anon` SELECT | 0 |
| 管理 / Ops Table 46 件への `anon` の任意権限 | 0 |
| 管理 / Ops Table 46 件への `authenticated` INSERT / UPDATE / DELETE | 0 |
| 利用者向け Table 17 件の `authenticated` SELECT/INSERT/UPDATE/DELETE | すべて維持（過剰 REVOKE 検出） |
| `service_role` が全 public Table へ CRUD 可能 | 79 / 79 |
| 実行時: `anon` が `admin_users` を読む | 0 行 |
| 実行時: `anon` の TRUNCATE | 拒否 |
| 実行時: `authenticated` の TRUNCATE | 拒否 |
| 実行時: `authenticated` の `admin_audit_logs` INSERT | 拒否 |
| 実行時: `authenticated` が service_role 専用 RPC を実行 | 拒否 |

### 6.1 テストが本当に落ちることの確認（Negative Control）

テストが空振りしていないことを確かめるため、わざと権限を戻して失敗を確認した。

```text
grant truncate on public.wardrobe_items to anon;
  → FAIL grant.anon.TRUNCATE on public tables : expected 0, got 1

grant insert on public.admin_audit_logs to authenticated;
  → FAIL ops_tables.authenticated.INSERT_UPDATE_DELETE : expected 0, got 1
```

権限を戻すと再び全件 PASS した。

---

## 7. `supabase db lint`

```text
error: 0
warning: 13 Function
```

`0039` に起因する warning は無い。§9 の分類は次のとおり。

### A. 実害なし（今回は修正しない）

| warning | 対象 | 判断根拠 |
| --- | --- | --- |
| `target type is different type than source type`（42804） | `billing_difference_codes` / `ai_validate_route` / `validate_ops_update_policy` / `preview_ops_admin_role_change` | いずれも `v text[] := '{}'` の初期化。`'{}'` は unknown リテラルで `text[]` へ正しく解決される。**実際に関数を実行して確認済み**（`ai_validate_route(...)` → `{primary_required}` / `billing_difference_codes(...)` → `{}`）。値の追加も `array_append` を使っており実行時型エラーは起きない。linter の誤検知。 |
| `unused variable "i"` / `auto variable "i" shadows` | `generate_ticket_public_id` / `generate_incident_public_id` / `generate_refund_public_id` / `generate_billing_customer_ref` / `generate_release_public_id` / `generate_admin_public_id` / `set_ops_incident_components` | `declare i integer` の後に `for i in 1..n loop` があり、FOR が独自の loop 変数を作るため宣言側が未使用になるだけ。動作に影響しない。 |
| `never read variable "v_open"` / `"v_resume_approval"` | `create_ops_admin_invitation` / `change_ops_release_status` | `select * into v_x ... ; if found then` の**存在確認イディオム**。値を読まないのは意図どおりで、設計ミスではない。 |

### B. 将来障害になり得る / C. 修正必須

**該当なし。** 実行時型エラー・NULL handling 不備・到達不能コード・
権限や security definer に関わる warning は 1 件も出ていない。

したがって `0040` の Correction Migration は作っていない。

---

## 8. Fresh Migration 再検証

```text
0001〜0039: 39 / 39 成功
SQL Error: 0
db lint error: 0
```

`0001〜0038` の Freeze も Git で確認した（§ 完了報告参照）。

---

## 9. 再現手順

```bash
# 0001〜0039 を空 DB へ Fresh 適用し、権限回帰テストまで通す
supabase/tests/local_harness/run_db_checks.sh

# db lint（要 plpgsql_check）
supabase db lint --db-url "postgresql://postgres@127.0.0.1:55432/postgres"
```

`supabase/tests/local_harness/` は**ローカル検証専用**で
`supabase/migrations/` の外にある。本番 / Staging には適用されない。

---

## 10. 残った Known Issue

### 10.1 legacy 33 relation への `anon` の CRUD 権限

`anon` は legacy 33 relation に対して SELECT / INSERT / UPDATE / DELETE の
**GRANT を持っている**（Supabase 既定の Default ACL 由来）。
今回の指示（§1-4 / §1-5 / §6）に従い、推測で REVOKE していない。

実効的な漏洩は無いことを実測で確認済み。

- 79 / 79 の Table で RLS 有効
- `admin_users` の SELECT policy は `{authenticated}` 限定 → `anon` は 0 行
- `admin_test_notification_logs` の policy は `auth.uid() = admin_user_id
  and is_admin()` → `anon` は成立しない

将来 `anon` の CRUD を legacy table から外す場合は、Flutter / Edge Function の
実利用を洗い出したうえで別 Phase・別 Correction Migration で行う。

### 10.2 `supabase_admin` の Default ACL

`supabase_admin` の public schema Default ACL は `arwdDxt` のまま。
`supabase_admin` は CLOSETTA の migration で Table を作らないため実害は無く、
Supabase 管理領域を壊さないよう意図的に対象外とした。

### 10.3 Sequence / Function の Default ACL

今回の対象は Table（`defaclobjtype = 'r'`）のみ。
Sequence（`anon` に `rwU`）と Function（`anon` に `X`）は現行設計のまま。
指示書の対象外であり、推測での変更はしていない。

### 10.4 本番 / Staging での再測定が必要

上記はすべて**ローカル再現環境**での実測値。
Staging / 本番へ適用したあとは、同じ SQL で ACL と Default ACL を
再測定して差分が無いことを確認すること（STAGING-1 で実施）。
