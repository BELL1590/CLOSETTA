-- =============================================================
-- CLOSETTA : 管理者一斉Push配信（ジョブキュー方式）
--
-- - notification_broadcasts: 配信リクエスト（冪等・件数・状態）
-- - notification_settings.announcement_enabled: 運営お知らせの受信可否
--   （既定 true。重要通知と宣伝を将来分離できるよう種類別フラグ）
-- - notification_jobs に 'admin_broadcast' 種別を許可
-- - increment_broadcast_counters: 送信ワーカーからの原子的な件数加算
-- RLS: 一般ユーザーは broadcasts 不可。管理者は SELECT のみ（履歴表示）。
-- 冪等。
-- =============================================================

-- お知らせ受信フラグ（種類別・宣伝と重要通知を同一視しない）
alter table public.notification_settings
  add column if not exists announcement_enabled boolean not null default true;

create table if not exists public.notification_broadcasts (
  id uuid primary key default gen_random_uuid(),
  created_by uuid not null references auth.users(id) on delete cascade,
  title text not null,
  body text not null,
  route text,
  audience text not null default 'all_active_users',
  status text not null default 'queued'
    check (status in ('queued', 'processing', 'completed',
                      'partially_failed', 'failed', 'cancelled')),
  target_count integer not null default 0,
  queued_count integer not null default 0,
  sent_count integer not null default 0,
  failed_count integer not null default 0,
  skipped_count integer not null default 0,
  idempotency_key text not null unique,
  created_at timestamptz not null default now(),
  started_at timestamptz,
  completed_at timestamptz
);

create index if not exists notification_broadcasts_admin_idx
  on public.notification_broadcasts(created_by, created_at desc);

alter table public.notification_broadcasts enable row level security;
-- 管理者本人が自分の配信履歴を SELECT できる。INSERT/UPDATE は service_role のみ。
drop policy if exists "notification_broadcasts_select_admin"
  on public.notification_broadcasts;
create policy "notification_broadcasts_select_admin"
  on public.notification_broadcasts
  for select
  using (auth.uid() = created_by and public.is_admin());

-- notification_jobs に admin_broadcast 種別を許可する。
alter table public.notification_jobs
  drop constraint if exists notification_jobs_notification_type_check;
alter table public.notification_jobs
  add constraint notification_jobs_notification_type_check
  check (notification_type in
    ('daily_outfit_reminder', 'wear_log_reminder', 'admin_broadcast'));

-- 送信ワーカー（send-notification-jobs）からの件数加算（service_role のみ）。
create or replace function public.increment_broadcast_counters(
  p_broadcast_id uuid,
  p_sent integer,
  p_failed integer,
  p_skipped integer
) returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.notification_broadcasts b
  set sent_count = b.sent_count + coalesce(p_sent, 0),
      failed_count = b.failed_count + coalesce(p_failed, 0),
      skipped_count = b.skipped_count + coalesce(p_skipped, 0),
      started_at = coalesce(b.started_at, now()),
      status = case
        when b.sent_count + b.failed_count + b.skipped_count
             + coalesce(p_sent, 0) + coalesce(p_failed, 0)
             + coalesce(p_skipped, 0) >= b.queued_count
          then (case when b.failed_count + coalesce(p_failed, 0) > 0
                     then 'partially_failed' else 'completed' end)
        else 'processing'
      end,
      completed_at = case
        when b.sent_count + b.failed_count + b.skipped_count
             + coalesce(p_sent, 0) + coalesce(p_failed, 0)
             + coalesce(p_skipped, 0) >= b.queued_count
          then now() else b.completed_at
      end
  where b.id = p_broadcast_id;
end;
$$;

revoke all on function
  public.increment_broadcast_counters(uuid, integer, integer, integer)
  from public, anon, authenticated;
