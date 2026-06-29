# Supabase へのスキーマ適用（重要）

⚠️ **migration ファイルを作成しただけでは Supabase Cloud には反映されません。**
Cloud 側で `public.users` が存在しない状態（`relation "public.users" does not exist`）は、
migration が未適用であることが原因です。下記のいずれかで適用してください。

## 方法A：Supabase CLI（推奨）

```bash
supabase link --project-ref <your-project-ref>
supabase db push   # supabase/migrations/0001 → 0005 を順に適用
```

## 方法B：SQL Editor で手動実行

CLI が使えない場合は、Supabase Dashboard → SQL Editor で
`supabase/migrations/` の各ファイルを **0001 → 0005 の順**に貼り付けて実行します。

最低限「ログイン後の Onboarding 地域保存」を通すだけなら、
**`0005_users_region_columns.sql` 単体**でも `public.users`（地域カラム・RLS・
Authトリガ・既存ユーザー補完）が整います（このファイルは自己完結・冪等）。
ただし wardrobe_items 等の他テーブルも使うため、最終的には全 migration を適用してください。

## 既存 Auth ユーザーの補完（手動）

trigger 追加前から存在する Auth ユーザーを `public.users` に補完：

```sql
insert into public.users (id, email, plan, onboarding_completed, created_at, updated_at)
select id, email, 'free', false, now(), now()
from auth.users
where id not in (select id from public.users)
on conflict (id) do nothing;
```

（`0005_users_region_columns.sql` の末尾にも同等の補完 SQL を含めています）

## 適用後の確認

```sql
select id, email, plan, prefecture, city, region_name, weather_area,
       onboarding_completed, onboarding_completed_at
from public.users;
```

- ログインユーザーが自分の行だけ select/insert/update できる（RLS）
- Onboarding で地域保存 → `onboarding_completed = true` に更新される

## セキュリティ

- Flutter 側に置くのは `SUPABASE_URL` と `SUPABASE_ANON_KEY` のみ。
- `service_role` キーや AI/天気の秘密鍵は Flutter に置かない（Edge Functions の secrets）。
