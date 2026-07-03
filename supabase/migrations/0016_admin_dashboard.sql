-- =============================================================
-- CLOSETTA Phase 5.29 : 管理者ユーザー・管理ダッシュボード
--
-- 1. admin_users テーブル（一般プロフィールと管理権限を分離）
-- 2. is_admin() RPC（boolean のみ返す・管理者一覧は返さない）
--
-- 方針:
--  - 管理者権限はクライアントから付与できない
--    （insert/update/delete のポリシーを一切作らない）
--  - 管理者追加は Dashboard / SQL / service_role のみ
--  - 本人は「自分が管理者かどうか」だけ確認できる
--  - Phase 5.28 の課金系 RLS / trigger には触れない
-- 冪等に書く。
-- =============================================================

-- ------------------------------------------------------------
-- 1. admin_users テーブル
-- ------------------------------------------------------------
create table if not exists public.admin_users (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null default 'owner',
  created_at timestamptz not null default now(),
  created_by uuid null references auth.users(id),
  constraint admin_users_role_check check (role in ('owner', 'support', 'readonly'))
);

alter table public.admin_users enable row level security;

-- 本人行のみ select 可（管理者一覧は取得できない）。
-- insert/update/delete のポリシーは作らない＝クライアントから書けない。
drop policy if exists "admin_users_select_self" on public.admin_users;
create policy "admin_users_select_self" on public.admin_users
  for select to authenticated
  using (user_id = auth.uid());

-- ------------------------------------------------------------
-- 2. 自分が管理者かどうかを返す RPC（boolean のみ）
-- ------------------------------------------------------------
create or replace function public.is_admin()
returns boolean
language sql
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.admin_users
    where user_id = auth.uid()
  );
$$;

revoke all on function public.is_admin() from public;
revoke all on function public.is_admin() from anon;
grant execute on function public.is_admin() to authenticated;
grant execute on function public.is_admin() to service_role;
