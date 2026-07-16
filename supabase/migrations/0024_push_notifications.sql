-- =============================================================
-- CLOSETTA Phase PROD-4 : Push通知（FCM Token・通知設定・通知ジョブ）
--
-- - device_push_tokens: 複数端末対応の FCM Token（installation 単位）。
--   登録/解除は Verify JWT ON の Edge Function（service_role）経由のみ。
--   一般クライアントは read/write 不可（Token 全文を返さない）。
-- - notification_settings: 通知設定（既定すべて OFF・IANA timezone）。
--   本人のみ read/write（auth.uid() = user_id）。
-- - notification_jobs: 配信ジョブ（dedupe_key で同一日重複なし）。
--   一般ユーザーは read/write 不可（service_role のみ）。
-- - claim_notification_jobs: 送信バッチの原子的な取得（sending ロック）。
-- 冪等。
-- =============================================================

-- ------------------------------------------------------------
-- device_push_tokens
-- ------------------------------------------------------------
create table if not exists public.device_push_tokens (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  installation_id uuid not null,
  platform text not null check (platform in ('ios', 'android')),
  -- 実送信には生 Token が必要（service_role のみ参照）。
  -- ログ・監査には token_hash（sha256 hex）のみを使う。
  token text not null,
  token_hash text not null,
  app_version text,
  locale text,
  timezone text not null default 'Asia/Tokyo',
  permission_status text,
  environment text not null default 'production',
  last_seen_at timestamptz not null default now(),
  last_refreshed_at timestamptz not null default now(),
  invalidated_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- 同一 Token は全体で1行（account switch では新 user へ付け替える）
create unique index if not exists device_push_tokens_token_hash_key
  on public.device_push_tokens(token_hash);
-- 端末（installation）は user ごとに1行（複数端末は行が分かれる）
create unique index if not exists device_push_tokens_user_installation_key
  on public.device_push_tokens(user_id, installation_id);
create index if not exists device_push_tokens_user_idx
  on public.device_push_tokens(user_id)
  where invalidated_at is null;

-- RLS: 一般ユーザーは一切アクセス不可（authenticated 向けポリシーを作らない）
alter table public.device_push_tokens enable row level security;

-- ------------------------------------------------------------
-- notification_settings（既定すべて OFF・おやすみ時間ロジックのみ既定 ON）
-- ------------------------------------------------------------
create table if not exists public.notification_settings (
  user_id uuid primary key references public.users(id) on delete cascade,
  master_enabled boolean not null default false,
  daily_outfit_enabled boolean not null default false,
  daily_outfit_time time not null default '07:30',
  wear_log_enabled boolean not null default false,
  wear_log_time time not null default '21:00',
  quiet_hours_enabled boolean not null default true,
  quiet_hours_start time not null default '22:00',
  quiet_hours_end time not null default '07:00',
  -- IANA timezone 名（例: Asia/Tokyo）。固定オフセットでは保存しない。
  timezone text not null default 'Asia/Tokyo',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.notification_settings enable row level security;
drop policy if exists "notification_settings_select" on public.notification_settings;
drop policy if exists "notification_settings_insert" on public.notification_settings;
drop policy if exists "notification_settings_update" on public.notification_settings;
create policy "notification_settings_select" on public.notification_settings
  for select using (auth.uid() = user_id);
create policy "notification_settings_insert" on public.notification_settings
  for insert with check (auth.uid() = user_id);
create policy "notification_settings_update" on public.notification_settings
  for update using (auth.uid() = user_id);

-- ------------------------------------------------------------
-- notification_jobs（enqueue → send の非同期キュー）
-- ------------------------------------------------------------
create table if not exists public.notification_jobs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  notification_type text not null
    check (notification_type in ('daily_outfit_reminder', 'wear_log_reminder')),
  scheduled_for timestamptz not null,
  -- type + user + local date（同一日重複なし・§22）
  dedupe_key text not null,
  -- 本文に個人情報・画像URL・Storage path を保存しない（§10）
  title text not null,
  body text not null,
  route text not null,
  route_params jsonb,
  status text not null default 'queued'
    check (status in ('queued', 'sending', 'sent', 'skipped', 'failed', 'retry')),
  attempt_count integer not null default 0,
  next_attempt_at timestamptz,
  sent_at timestamptz,
  skipped_at timestamptz,
  failed_at timestamptz,
  error_code text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists notification_jobs_dedupe_key
  on public.notification_jobs(dedupe_key);
create index if not exists notification_jobs_pending_idx
  on public.notification_jobs(status, next_attempt_at)
  where status in ('queued', 'retry');

-- RLS: 一般ユーザーは一切アクセス不可（authenticated 向けポリシーを作らない）
alter table public.notification_jobs enable row level security;

-- ------------------------------------------------------------
-- claim_notification_jobs: 送信対象のジョブを原子的に確保する
-- （sending ロック・二重送信防止・service_role のみ実行可能）
-- ------------------------------------------------------------
create or replace function public.claim_notification_jobs(p_limit integer)
returns setof public.notification_jobs
language plpgsql
security definer
set search_path = public
as $$
begin
  return query
  update public.notification_jobs j
  set status = 'sending',
      attempt_count = j.attempt_count + 1,
      updated_at = now()
  where j.id in (
    select id from public.notification_jobs
    where status in ('queued', 'retry')
      and (next_attempt_at is null or next_attempt_at <= now())
    order by scheduled_for
    limit greatest(1, least(coalesce(p_limit, 50), 200))
    for update skip locked
  )
  returning j.*;
end;
$$;

revoke all on function public.claim_notification_jobs(integer)
  from public, anon, authenticated;
