-- =============================================================
-- CLOSETTA Phase 5.7 : public.users の地域カラム追加 + 自己完結セットアップ
--
-- このファイルは「冪等」かつ「自己完結」。0001-0004 が未適用の Cloud でも
-- 単体で public.users（プロフィール）を整備できる。
-- 通常は `supabase db push` で 0001→0005 を順に適用すること。
-- =============================================================

-- 0001 が未適用の環境向け：users が無ければ作成（地域カラム含む）
create table if not exists public.users (
  id uuid primary key references auth.users(id) on delete cascade,
  email text,
  display_name text,
  avatar_url text,
  gender text,
  style_preferences jsonb not null default '[]'::jsonb,
  usage_purposes jsonb not null default '[]'::jsonb,
  frequent_scenes jsonb not null default '[]'::jsonb,
  plan text not null default 'free',
  is_premium boolean not null default false,
  prefecture text,
  city text,
  region_name text,
  weather_area text,
  onboarding_completed boolean not null default false,
  onboarding_completed_at timestamptz,
  default_location_id uuid,
  weather_enabled boolean not null default true,
  use_current_location boolean not null default false,
  weather_notification_enabled boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- 既に部分的な users がある環境向け：アプリが使う全カラムを補完（冪等）。
-- 最小サンプルSQL等で作られた不完全な users（default_location_id 欠落など）でも
-- このファイル単体で完全な状態に修復できる。
alter table public.users add column if not exists email text;
alter table public.users add column if not exists display_name text;
alter table public.users add column if not exists avatar_url text;
alter table public.users add column if not exists gender text;
alter table public.users add column if not exists style_preferences jsonb not null default '[]'::jsonb;
alter table public.users add column if not exists usage_purposes jsonb not null default '[]'::jsonb;
alter table public.users add column if not exists frequent_scenes jsonb not null default '[]'::jsonb;
alter table public.users add column if not exists plan text not null default 'free';
alter table public.users add column if not exists onboarding_completed boolean not null default false;
alter table public.users add column if not exists default_location_id uuid;
alter table public.users add column if not exists weather_enabled boolean not null default true;
alter table public.users add column if not exists use_current_location boolean not null default false;
alter table public.users add column if not exists weather_notification_enabled boolean not null default false;
alter table public.users add column if not exists created_at timestamptz not null default now();
alter table public.users add column if not exists updated_at timestamptz not null default now();
-- 地域・課金関連
alter table public.users add column if not exists is_premium boolean not null default false;
alter table public.users add column if not exists prefecture text;
alter table public.users add column if not exists city text;
alter table public.users add column if not exists region_name text;
alter table public.users add column if not exists weather_area text;
alter table public.users add column if not exists onboarding_completed_at timestamptz;

create index if not exists users_email_idx on public.users(email);
create index if not exists users_plan_idx on public.users(plan);
create index if not exists users_onboarding_completed_idx on public.users(onboarding_completed);

-- updated_at 自動更新（既存があれば再定義）
create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists set_users_updated_at on public.users;
create trigger set_users_updated_at
  before update on public.users
  for each row execute function public.set_updated_at();

-- RLS（自分のプロフィールのみ select/insert/update）
alter table public.users enable row level security;

drop policy if exists "users can read own profile" on public.users;
create policy "users can read own profile"
  on public.users for select to authenticated
  using (auth.uid() = id);

drop policy if exists "users can insert own profile" on public.users;
create policy "users can insert own profile"
  on public.users for insert to authenticated
  with check (auth.uid() = id);

drop policy if exists "users can update own profile" on public.users;
create policy "users can update own profile"
  on public.users for update to authenticated
  using (auth.uid() = id) with check (auth.uid() = id);

-- Auth ユーザー作成時に public.users を自動作成
create or replace function public.handle_new_auth_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.users (id, email, plan, onboarding_completed, created_at, updated_at)
  values (new.id, new.email, 'free', false, now(), now())
  on conflict (id) do nothing;

  insert into public.user_credit_balances (user_id)
  values (new.id)
  on conflict (user_id) do nothing;

  return new;
exception
  when undefined_table then
    -- user_credit_balances 未作成の環境でも users 作成は成立させる
    insert into public.users (id, email, plan, onboarding_completed, created_at, updated_at)
    values (new.id, new.email, 'free', false, now(), now())
    on conflict (id) do nothing;
    return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_auth_user();

-- 既存 Auth ユーザー（trigger 追加前）を補完
insert into public.users (id, email, plan, onboarding_completed, created_at, updated_at)
select id, email, 'free', false, now(), now()
from auth.users
where id not in (select id from public.users)
on conflict (id) do nothing;
