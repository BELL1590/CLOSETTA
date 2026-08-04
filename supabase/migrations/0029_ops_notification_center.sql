-- =============================================================
-- CLOSETTA Phase OPS-NOTIFY : Ops通知センター（予約配信・キャンセル・集計）
--
-- 既存 Push 基盤（0024 / 0025 / 0026）を作り直さず拡張する。
--
-- 監査で確認した既存不具合の修正（実装指示書 §4）:
--   claim_notification_jobs() が scheduled_for を見ていないため、
--   未来日時の予約 Job も即座に claim されてしまう。
--   予約配信 UI より先に `scheduled_for <= now()` を必ず追加する。
--
-- 方針:
--  1. Audience は固定 Schema のみ（任意 SQL・任意カラム名・任意 JSONPath 不可）
--  2. 予約は最大 90 日先。過去日時は Edge Function 側で 400
--  3. cancelled Job は絶対に claim しない
--  4. ブラウザ用の INSERT / UPDATE / DELETE ポリシーは作らない
--  5. 集計 RPC は Push Token・token_hash・メール・本文一覧・User ID 一覧を返さない
--  6. 既存の冪等キー・Rate Limit・Retry・無効 Token 自動無効化を壊さない
--
-- 冪等に書く。
-- =============================================================

-- ------------------------------------------------------------
-- 1. notification_broadcasts の拡張（実装指示書 §5.1）
-- ------------------------------------------------------------
alter table public.notification_broadcasts
  add column if not exists scheduled_for timestamptz not null default now();
alter table public.notification_broadcasts
  add column if not exists audience_config jsonb not null default '{}'::jsonb;
alter table public.notification_broadcasts
  add column if not exists cancelled_at timestamptz;
alter table public.notification_broadcasts
  add column if not exists cancelled_by uuid references auth.users(id);
alter table public.notification_broadcasts
  add column if not exists updated_at timestamptz not null default now();

-- audience_config は固定 Schema のみ許可する（§5.2）。
-- - 未知のキーを持てない（`-` 演算子で 3 キーを取り除くと空になること）
-- - plan / platform は allowlist
-- - appVersion は null または短い安全な文字列（完全一致用）
-- CHECK 制約には副問い合わせ・集合関数を書けないため、すべて純粋な式で表す。
alter table public.notification_broadcasts
  drop constraint if exists notification_broadcasts_audience_config_check;
alter table public.notification_broadcasts
  add constraint notification_broadcasts_audience_config_check check (
    jsonb_typeof(audience_config) = 'object'
    and (audience_config - 'plan' - 'platform' - 'appVersion') = '{}'::jsonb
    and coalesce(audience_config ->> 'plan', 'all')
        in ('all', 'free', 'premium')
    and coalesce(audience_config ->> 'platform', 'all')
        in ('all', 'android', 'ios')
    and (
      audience_config -> 'appVersion' is null
      or jsonb_typeof(audience_config -> 'appVersion') = 'null'
      or (
        jsonb_typeof(audience_config -> 'appVersion') = 'string'
        and audience_config ->> 'appVersion' ~ '^[0-9A-Za-z._+-]{1,20}$'
      )
    )
  );

-- 予約は最大 90 日先まで（now() は CHECK に書けないため列同士で比較する。
-- 「過去日時の拒否」は Edge Function 側で 400 を返す・§7.2）。
alter table public.notification_broadcasts
  drop constraint if exists notification_broadcasts_schedule_window_check;
alter table public.notification_broadcasts
  add constraint notification_broadcasts_schedule_window_check
  check (scheduled_for <= created_at + interval '90 days');

drop trigger if exists set_notification_broadcasts_updated_at
  on public.notification_broadcasts;
create trigger set_notification_broadcasts_updated_at
  before update on public.notification_broadcasts
  for each row execute function public.set_updated_at();

create index if not exists notification_broadcasts_scheduled_idx
  on public.notification_broadcasts(scheduled_for desc);
create index if not exists notification_broadcasts_status_idx
  on public.notification_broadcasts(status, created_at desc);

-- ------------------------------------------------------------
-- 2. notification_jobs にキャンセル状態を追加（§5.3）
-- ------------------------------------------------------------
alter table public.notification_jobs
  add column if not exists cancelled_at timestamptz;

-- 既存状態（queued / sending / sent / skipped / failed / retry）は維持し、
-- cancelled を追加する。
alter table public.notification_jobs
  drop constraint if exists notification_jobs_status_check;
alter table public.notification_jobs
  add constraint notification_jobs_status_check
  check (status in ('queued', 'sending', 'sent', 'skipped',
                    'failed', 'retry', 'cancelled'));

-- 送信対象の絞り込みに scheduled_for を使うようになったため index を張り直す。
drop index if exists public.notification_jobs_pending_idx;
create index if not exists notification_jobs_pending_idx
  on public.notification_jobs(scheduled_for, next_attempt_at)
  where status in ('queued', 'retry');

-- 一斉配信のキャンセル時に broadcast_id で未送信 Job を引くための index。
create index if not exists notification_jobs_broadcast_idx
  on public.notification_jobs((route_params ->> 'broadcast_id'))
  where notification_type = 'admin_broadcast';

-- ------------------------------------------------------------
-- 3. claim_notification_jobs の修正（§4 / §5.4）
--
-- 修正前は scheduled_for を見ておらず、未来日時の予約 Job も即 claim された。
-- claim 条件:
--   status が queued または retry（cancelled / sending / sent は対象外）
--   scheduled_for <= now()
--   next_attempt_at が null または now 以下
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
      -- 予約配信: 予定時刻に到達した Job だけを送信対象にする。
      and scheduled_for <= now()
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
grant execute on function public.claim_notification_jobs(integer) to service_role;

-- ------------------------------------------------------------
-- 4. notification_broadcasts の RLS（§5.5）
--
-- Permission を正本にする。ただし OPS-1 の方針
-- 「既存 Flutter 管理画面は Ops 移行完了まで読み取り専用フォールバックとして
--   残す」を守るため、既存条件（作成者本人 かつ is_admin()）も残す。
-- 追加した第1条件が Ops 用、第2条件は 0026 と同一で既存の権限を広げない。
--
-- INSERT / UPDATE / DELETE のブラウザ用ポリシーは作らない
-- （書き込みは service_role の Edge Function のみ）。
-- ------------------------------------------------------------
drop policy if exists "notification_broadcasts_select_admin"
  on public.notification_broadcasts;
create policy "notification_broadcasts_select_admin"
  on public.notification_broadcasts
  for select
  using (
    public.has_admin_permission('notification.read')
    or (auth.uid() = created_by and public.is_admin())
  );

-- ------------------------------------------------------------
-- 5. Ops 通知センターの集計 RPC（§5.6）
--
-- 返すのは件数と時刻だけ。Push Token / token_hash / メール / JWT /
-- 本文一覧 / User ID 一覧は返さない。
-- ------------------------------------------------------------
create or replace function public.get_ops_notification_summary()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_since timestamptz := now() - interval '24 hours';
begin
  if not public.has_admin_permission('notification.read') then
    raise exception 'permission denied' using errcode = '42501';
  end if;

  return jsonb_build_object(
    'broadcastCount24h',
      (select count(*) from public.notification_broadcasts
       where created_at >= v_since),
    'queuedCount',
      (select count(*) from public.notification_jobs
       where status in ('queued', 'retry')),
    'processingCount',
      (select count(*) from public.notification_jobs
       where status = 'sending'),
    'scheduledCount',
      (select count(*) from public.notification_jobs
       where status in ('queued', 'retry') and scheduled_for > now()),
    'failedCount24h',
      (select count(*) from public.notification_jobs
       where status = 'failed' and updated_at >= v_since),
    'sentCount24h',
      (select count(*) from public.notification_jobs
       where status = 'sent' and sent_at >= v_since),
    'invalidTokenCount',
      (select count(*) from public.device_push_tokens
       where invalidated_at is not null),
    'generatedAt',
      to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
  );
end;
$$;

revoke all on function public.get_ops_notification_summary() from public, anon;
grant execute on function public.get_ops_notification_summary() to authenticated;
grant execute on function public.get_ops_notification_summary() to service_role;
