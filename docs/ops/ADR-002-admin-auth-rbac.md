# ADR-002: 管理者認証・MFA・RBAC

- 状態: 採用
- 日付: Phase OPS-1
- 関連 migration: `supabase/migrations/0028_ops_admin_rbac_audit.sql`

---

## 背景（監査結果）

既存の管理者基盤は Phase 5.29（`0016_admin_dashboard.sql`）で作られている。

```sql
create table if not exists public.admin_users (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null default 'owner',
  created_at timestamptz not null default now(),
  created_by uuid null references auth.users(id),
  constraint admin_users_role_check check (role in ('owner', 'support', 'readonly'))
);
```

- RLS 有効。**SELECT self のみ**で、insert/update/delete のポリシーは存在しない
  → ブラウザから権限を付与できない設計になっている。
- `is_admin()` は security definer で boolean だけを返す。
- `is_admin()` は `0025_admin_test_notification_logs.sql` と
  `0026_notification_broadcasts.sql` の RLS から参照されている。
- Supabase の MFA は **未使用**（`lib/` に `auth.mfa` の参照なし）。
- Permission の概念はなく、`role` は事実上使われていなかった。

---

## 決定 1: RBAC は「案A（`admin_users` 拡張）」

`admin_users` は既に `user_id` 主キー + 単一 `role` + `created_by` を持つ。
案B の `admin_user_roles` を追加すると `admin_users` と 1:1 の重複になり、
「どちらが正か」が曖昧になる。よって:

- `admin_users` を拡張する
  - `is_active boolean not null default true`
  - `display_name text`（メール禁止・40 文字以内を CHECK で強制）
  - `updated_at timestamptz`（`set_updated_at()` トリガ）
  - `role` の CHECK を `owner / operations_admin / support / billing / readonly` へ拡張
    （既存 3 値はそのまま有効）
- Permission は別テーブルにする
  - `admin_permissions`（カタログ）
  - `admin_role_permissions`（Role → Permission）
  - どちらも **RLS 有効・ポリシーなし**＝ security definer 経由でしか読めない

多重 Role が必要になった時点で `admin_user_roles` を追加できる余地は残している
（`admin_role_permissions` はそのまま再利用できる）。

---

## 決定 2: `is_admin()` は `is_active` を見る

```sql
select exists (
  select 1 from public.admin_users
  where user_id = auth.uid() and is_active
);
```

`is_active` の既定は `true` のため既存の管理者行は挙動が変わらない（互換）。
無効化した管理者が既存 RLS を通り抜けないようにするための
**強化**であり、権限を緩める変更ではない。

シグネチャ・grant（`authenticated` / `service_role`）は変更しない。

---

## 決定 3: 高権限は AAL2 必須

`has_admin_permission(p_permission_key)` は次をすべて満たす時だけ true を返す。

1. `auth.uid()` の `admin_users` 行が存在する
2. `is_active` である
3. その `role` に該当 Permission が割り当てられている
4. `auth.jwt() ->> 'aal' = 'aal2'`

`dashboard.read` も例外にしない。よって **AAL1 では Dashboard も監査ログも
一切読めない**。UI ではなく DB 側で強制されるため、UI の改ざんでは突破できない。

`get_current_admin_context()` だけは AAL1 でも成功する。これは
「管理者だが MFA 未達」を UI に伝えて MFA 登録画面へ誘導するためで、
返す `permissions` は必ず空配列、`mfaRequired: true` になる。

非管理者・無効化済みは `errcode = '42501'` を raise する（PostgREST は 403）。
「管理者が存在しない」と「無効化されている」で応答を変えない
（アカウントの存在有無を漏らさない）。

---

## 決定 4: 初期 Role → Permission

| Permission | owner | operations_admin | support | billing | readonly |
| --- | :-: | :-: | :-: | :-: | :-: |
| dashboard.read | ● | ● | ● | ● | ● |
| audit.read | ● | ● | | | ● |
| system.read | ● | ● | ● | ● | ● |
| faq.read | ● | ● | ● | | ● |
| faq.write | ● | ● | | | |
| ticket.read | ● | ● | ● | ● | ● |
| ticket.reply | ● | ● | ● | | |
| notification.read | ● | ● | ● | | ● |
| notification.preview | ● | ● | | | |
| notification.send | ● | ● | | | |
| incident.read | ● | ● | ● | | ● |
| incident.write | ● | ● | | | |
| billing.read | ● | | | ● | ● |
| refund.approve | ● | | | ● | |
| ai.read | ● | ● | | | ● |
| ai.route.write | ● | | | | |
| release.read | ● | ● | | | ● |
| release.write | ● | ● | | | |
| user.sensitive.read | ● | | | | |
| admin.manage | ● | | | | |

後続 Phase 用の Permission も **無条件 true にはしない**。
Route は用意するが、権限がなければ `/unauthorized` になる。

---

## 決定 5: MFA は Supabase TOTP

- enroll: `supabase.auth.mfa.enroll({ factorType: 'totp' })` → QR / secret
- verify: `challenge` → `verify` → セッションが `aal2` へ昇格
- 既に factor がある場合は enroll を飛ばして challenge のみ
- Supabase はリカバリコードを提供しないため、**バックアップ端末に 2 つ目の
  factor を登録する**運用を `/mfa` 画面と Docs に明記する
- 全員が factor を失った場合は Supabase 管理者による factor 削除が必要
  （Break-glass。`CLOUDFLARE_ACCESS_SETUP.md` に記載）

---

## 決定 6: 権限付与はブラウザから行わない

`admin_users` / `admin_permissions` / `admin_role_permissions` のいずれにも
`authenticated` 向けの INSERT / UPDATE / DELETE ポリシーと権限を与えない。
管理者の追加・Role 変更・無効化は Supabase Dashboard または SQL（service_role）
から行う。Ops の `/settings`（`admin.manage`）は後続 Phase で、
Edge Function 経由の実装として検討する。

---

## 影響

- `is_admin()` のシグネチャと grant は変更しない（互換）。
- 既存の Push Broadcast RLS（`auth.uid() = created_by and public.is_admin()`）は
  そのまま維持される。
- 管理者を無効化すると、`is_admin()` に依存する既存 RLS からも締め出される
  （意図した変更）。
- Phase OPS-MIGRATE-ADMIN で Flutter アプリ内の管理画面・管理者導線は撤去した。
  管理操作は Cloudflare Access + Supabase Auth + TOTP AAL2 + RBAC で保護された
  CLOSETTA Ops Web からのみ行う。

---

## 未確認

- 実 Supabase での TOTP 登録・Challenge の挙動
- `auth.jwt() ->> 'aal'` の値（Supabase の仕様どおり `aal1` / `aal2` を想定）
- 本番 `admin_users` への行投入と Role 割当
