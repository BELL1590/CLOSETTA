-- =============================================================
-- CLOSETTA Phase OPS-5 : 課金運用・Webhook 再処理・返金申請ワークフロー
--
-- 監査で確認した最新番号 0034 の次として 0035 を採番した。
-- **既存 migration は書き換えない**（関数の create or replace のみ行う）。
--
-- 方針:
--   1. **最優先**: 一時失敗した Webhook が再送で duplicate 扱いされ、
--      再処理されない問題を直す。processed の二重処理は引き続き防ぐ
--   2. raw body / Receipt / 注文 ID 全文 / メール / RevenueCat Secret を
--      保存しない（列そのものを作らない）
--   3. Ops から plan を直接変更する機能を作らない
--   4. 返金は自動実行しない。承認とストア返金実行を区別する
--   5. 申請者本人による自己承認を禁止する
--   6. 完了しても plan を直接変更しない。RevenueCat 再同期で確認する
--   7. `plan_source = admin / promo` を尊重する（既存 RPC のまま）
--   8. 管理テーブルに INSERT / UPDATE / DELETE のブラウザ用ポリシーを作らない
--   9. 書き込みは security definer RPC のみ。AAL2 + Permission を要求
--  10. 価格・通貨は保存していないため MRR / 売上を扱わない
--
-- 冪等に書く。
-- =============================================================

-- ------------------------------------------------------------
-- 1. Permission 追加（0028 のカタログへ足す）
-- ------------------------------------------------------------
insert into public.admin_permissions (permission_key, description) values
  ('billing.reconcile', 'RevenueCat 現在状態との再同期（OPS-5）'),
  ('refund.request',    '返金申請の作成・提出（OPS-5）'),
  ('refund.complete',   '外部返金手続きの完了記録（OPS-5）')
on conflict (permission_key) do update
  set description = excluded.description;

insert into public.admin_role_permissions (role, permission_key) values
  ('owner', 'billing.reconcile'),
  ('owner', 'refund.request'),
  ('owner', 'refund.complete'),
  ('operations_admin', 'billing.read'),
  ('operations_admin', 'billing.reconcile'),
  ('operations_admin', 'refund.request'),
  ('support', 'refund.request'),
  ('billing', 'billing.reconcile'),
  ('billing', 'refund.request'),
  ('billing', 'refund.complete')
on conflict (role, permission_key) do nothing;

-- readonly は billing.read のみ（0028 のまま。再同期・申請は持たない）。

-- ------------------------------------------------------------
-- 2. revenuecat_webhook_events の拡張（§1 最優先修正）
--
-- 旧: received / processed / failed
-- 新: received / processing / retry / processed / failed_terminal
--
-- raw body・Receipt・注文 ID を保存する列は追加しない。
-- ------------------------------------------------------------
alter table public.revenuecat_webhook_events
  add column if not exists attempt_count integer not null default 0,
  add column if not exists last_attempt_at timestamptz,
  add column if not exists next_attempt_at timestamptz,
  add column if not exists processing_started_at timestamptz,
  add column if not exists last_error_code text,
  add column if not exists updated_at timestamptz not null default now();

-- 旧 failed を retry へ移行する（再処理できるようにする）。
update public.revenuecat_webhook_events
set status = 'retry'
where status = 'failed';

alter table public.revenuecat_webhook_events
  drop constraint if exists revenuecat_webhook_events_status_check;
alter table public.revenuecat_webhook_events
  add constraint revenuecat_webhook_events_status_check
  check (status in ('received', 'processing', 'retry', 'processed',
                    'failed_terminal'));

-- エラーコードは短い固定コードのみ（例外全文・Provider 応答を入れない）。
alter table public.revenuecat_webhook_events
  drop constraint if exists revenuecat_webhook_events_error_code_format;
alter table public.revenuecat_webhook_events
  add constraint revenuecat_webhook_events_error_code_format
  check (last_error_code is null
         or last_error_code ~ '^[a-z][a-z0-9_]{0,39}$');

create index if not exists rc_webhook_events_status_idx
  on public.revenuecat_webhook_events(status, next_attempt_at);

drop trigger if exists set_revenuecat_webhook_events_updated_at
  on public.revenuecat_webhook_events;
create trigger set_revenuecat_webhook_events_updated_at
  before update on public.revenuecat_webhook_events
  for each row execute function public.set_updated_at();

-- 再試行の間隔（分）: 1 / 5 / 30 / 120。最大 6 回で failed_terminal。
create or replace function public.revenuecat_webhook_backoff_minutes(
  p_attempt integer
) returns integer
language sql
immutable
set search_path = public
as $$
  select case
    when coalesce(p_attempt, 1) <= 1 then 1
    when p_attempt = 2 then 5
    when p_attempt = 3 then 30
    else 120
  end;
$$;

revoke all on function public.revenuecat_webhook_backoff_minutes(integer)
  from public, anon, authenticated;
grant execute on function public.revenuecat_webhook_backoff_minutes(integer)
  to service_role;

-- Webhook イベントの claim。
--
-- 返却 outcome:
--   claimed           … 処理してよい（新規 or retry or stale processing）
--   already_processed … 既に成功済み。**二重処理しない**（200 duplicate）
--   in_progress       … 別インスタンスが処理中（stale 前）
--   retry_later       … 次回試行時刻がまだ来ていない
--   terminal          … 恒久失敗として打ち切り済み
--
-- **raw body・Receipt・注文 ID は受け取らないし保存しない。**
create or replace function public.claim_revenuecat_webhook_event(
  p_event_id text,
  p_event_type text,
  p_app_user_id text,
  p_environment text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.revenuecat_webhook_events%rowtype;
  -- 処理中のまま放置された行を再 claim できるようにする閾値。
  v_stale interval := interval '10 minutes';
  v_max_attempts constant integer := 6;
begin
  -- 新規は processing で確保する（received のまま放置しない）。
  insert into public.revenuecat_webhook_events (
    event_id, event_type, app_user_id, environment, status,
    attempt_count, last_attempt_at, processing_started_at
  ) values (
    p_event_id, p_event_type, p_app_user_id, p_environment, 'processing',
    1, now(), now()
  )
  on conflict (event_id) do nothing;

  if found then
    return jsonb_build_object('outcome', 'claimed', 'attemptCount', 1);
  end if;

  -- 既存行を確保して状態を見る。
  select * into v_row from public.revenuecat_webhook_events
  where event_id = p_event_id
  for update;

  if not found then
    -- 競合で消えた場合は次回の再送に委ねる。
    return jsonb_build_object('outcome', 'retry_later');
  end if;

  -- 成功済みは何度再送されても再処理しない。
  if v_row.status = 'processed' then
    return jsonb_build_object('outcome', 'already_processed');
  end if;

  if v_row.status = 'failed_terminal' then
    return jsonb_build_object('outcome', 'terminal',
                              'attemptCount', v_row.attempt_count);
  end if;

  -- 処理中。stale を過ぎていれば再 claim できる。
  if v_row.status = 'processing' then
    if v_row.processing_started_at is not null
       and v_row.processing_started_at > now() - v_stale then
      return jsonb_build_object('outcome', 'in_progress',
                                'attemptCount', v_row.attempt_count);
    end if;
  end if;

  -- retry は次回試行時刻を過ぎていれば再 claim できる。
  if v_row.status = 'retry'
     and v_row.next_attempt_at is not null
     and v_row.next_attempt_at > now() then
    return jsonb_build_object('outcome', 'retry_later',
                              'attemptCount', v_row.attempt_count);
  end if;

  -- ここまで来たら再処理してよい（received / retry / stale processing）。
  update public.revenuecat_webhook_events
  set status = 'processing',
      attempt_count = v_row.attempt_count + 1,
      last_attempt_at = now(),
      processing_started_at = now(),
      -- 再送で type / environment が補完されることがある。
      event_type = coalesce(p_event_type, event_type),
      environment = coalesce(p_environment, environment)
  where event_id = p_event_id;

  return jsonb_build_object(
    'outcome', 'claimed',
    'attemptCount', v_row.attempt_count + 1,
    'maxAttempts', v_max_attempts
  );
end;
$$;

revoke all on function public.claim_revenuecat_webhook_event(
  text, text, text, text) from public, anon, authenticated;
grant execute on function public.claim_revenuecat_webhook_event(
  text, text, text, text) to service_role;

-- 処理結果の確定。
--
-- p_outcome: processed / transient / terminal
-- p_error_code は短い固定コードのみ（Provider 応答全文を渡さない）。
create or replace function public.complete_revenuecat_webhook_event(
  p_event_id text,
  p_outcome text,
  p_error_code text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.revenuecat_webhook_events%rowtype;
  v_status text;
  v_max_attempts constant integer := 6;
begin
  if p_outcome not in ('processed', 'transient', 'terminal') then
    raise exception 'invalid outcome' using errcode = '22023';
  end if;
  if p_error_code is not null
     and p_error_code !~ '^[a-z][a-z0-9_]{0,39}$' then
    raise exception 'invalid error code' using errcode = '22023';
  end if;

  select * into v_row from public.revenuecat_webhook_events
  where event_id = p_event_id for update;
  if not found then
    raise exception 'webhook event not found' using errcode = 'P0002';
  end if;

  if p_outcome = 'processed' then
    v_status := 'processed';
  elsif p_outcome = 'terminal' then
    v_status := 'failed_terminal';
  elsif v_row.attempt_count >= v_max_attempts then
    v_status := 'failed_terminal';
  else
    v_status := 'retry';
  end if;

  update public.revenuecat_webhook_events
  set status = v_status,
      processed_at = case when v_status = 'processed' then now()
                          else processed_at end,
      processing_started_at = null,
      next_attempt_at = case
        when v_status = 'retry'
        then now() + make_interval(mins =>
          public.revenuecat_webhook_backoff_minutes(v_row.attempt_count))
        else null end,
      last_error_code = p_error_code,
      -- 旧列（error_code）も同じ固定コードで揃えておく。
      error_code = p_error_code
  where event_id = p_event_id;

  return jsonb_build_object('status', v_status,
                            'attemptCount', v_row.attempt_count);
end;
$$;

revoke all on function public.complete_revenuecat_webhook_event(
  text, text, text) from public, anon, authenticated;
grant execute on function public.complete_revenuecat_webhook_event(
  text, text, text) to service_role;

-- ------------------------------------------------------------
-- 3. billing_customer_refs
--
-- Ops の画面・URL で User UUID を主表示しないための参照 ID。
-- **メールや UUID 先頭から生成しない**（ランダム）。Flutter へは返さない。
-- ------------------------------------------------------------
create table if not exists public.billing_customer_refs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid unique not null references auth.users(id) on delete cascade,
  customer_ref text unique not null,
  created_at timestamptz not null default now(),

  constraint billing_customer_refs_format
    check (customer_ref ~ '^CUS-[0-9A-Z]{10}$')
);

create or replace function public.generate_billing_customer_ref()
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_alphabet constant text := '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  v_candidate text;
  v_suffix text;
  i integer;
begin
  for attempt in 1..10 loop
    v_suffix := '';
    for i in 1..10 loop
      v_suffix := v_suffix ||
        substr(v_alphabet, 1 + floor(random() * length(v_alphabet))::int, 1);
    end loop;
    v_candidate := 'CUS-' || v_suffix;
    if not exists (
      select 1 from public.billing_customer_refs
      where customer_ref = v_candidate
    ) then
      return v_candidate;
    end if;
  end loop;
  raise exception 'OPS_BILLING_UNEXPECTED' using errcode = '22023';
end;
$$;

revoke all on function public.generate_billing_customer_ref()
  from public, anon, authenticated;
grant execute on function public.generate_billing_customer_ref()
  to service_role;

-- user_id から customer_ref を得る（無ければ作る）。service_role のみ。
create or replace function public.ensure_billing_customer_ref(p_user_id uuid)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ref text;
begin
  select customer_ref into v_ref from public.billing_customer_refs
  where user_id = p_user_id;
  if v_ref is not null then
    return v_ref;
  end if;

  insert into public.billing_customer_refs (user_id, customer_ref)
  values (p_user_id, public.generate_billing_customer_ref())
  on conflict (user_id) do nothing;

  select customer_ref into v_ref from public.billing_customer_refs
  where user_id = p_user_id;
  return v_ref;
end;
$$;

revoke all on function public.ensure_billing_customer_ref(uuid)
  from public, anon, authenticated;
grant execute on function public.ensure_billing_customer_ref(uuid)
  to service_role;

-- ------------------------------------------------------------
-- 4. billing_reconciliation_runs
--
-- Provider レスポンス全文・Receipt・注文 ID・メールを保存しない。
-- before/after は **正規化済みの安全なフィールドだけ**を入れる。
-- ------------------------------------------------------------
create table if not exists public.billing_reconciliation_runs (
  id uuid primary key default gen_random_uuid(),
  customer_ref_id uuid not null
    references public.billing_customer_refs(id) on delete cascade,
  requested_by uuid not null references auth.users(id) on delete restrict,
  reason_code text not null,
  status text not null default 'queued',
  idempotency_key uuid,
  preview_only boolean not null default false,
  before_snapshot jsonb,
  after_snapshot jsonb,
  difference_codes text[] not null default '{}',
  provider_result_code text,
  started_at timestamptz,
  completed_at timestamptz,
  created_at timestamptz not null default now(),

  constraint billing_reconciliation_reason_check
    check (reason_code in ('manual_check', 'purchase_not_reflected',
                           'restore_not_reflected', 'webhook_failure',
                           'refund_followup', 'support_request')),
  constraint billing_reconciliation_status_check
    check (status in ('queued', 'processing', 'matched', 'corrected',
                      'no_subscription', 'retry', 'failed')),
  -- Provider の結果は短い固定コードのみ。
  constraint billing_reconciliation_result_format
    check (provider_result_code is null
           or provider_result_code ~ '^[a-z][a-z0-9_]{0,39}$')
);

create unique index if not exists billing_reconciliation_idempotency_idx
  on public.billing_reconciliation_runs(idempotency_key)
  where idempotency_key is not null;
create index if not exists billing_reconciliation_customer_idx
  on public.billing_reconciliation_runs(customer_ref_id, created_at desc);

-- ------------------------------------------------------------
-- 5. billing_refund_requests
--
-- **金額・通貨を保存しない**（正確な値を持っていないため推測しない）。
-- Receipt・注文 ID 全文・メール・Ticket 本文を保存しない。
-- ------------------------------------------------------------
create table if not exists public.billing_refund_requests (
  id uuid primary key default gen_random_uuid(),
  public_id text unique not null,
  customer_ref_id uuid not null
    references public.billing_customer_refs(id) on delete restrict,
  support_ticket_id uuid
    references public.support_tickets(id) on delete set null,
  store text,
  product_id text,
  environment text,
  reason_code text not null,
  reason_note text,
  status text not null default 'draft',
  requested_by uuid not null references auth.users(id) on delete restrict,
  reviewed_by uuid references auth.users(id) on delete set null,
  completed_by uuid references auth.users(id) on delete set null,
  requested_at timestamptz not null default now(),
  reviewed_at timestamptz,
  completed_at timestamptz,
  external_action_code text,
  -- 注文 ID 全文は保存しない。末尾数桁のみのマスク済み参照。
  external_reference_masked text,
  expected_version integer not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  constraint billing_refund_public_id_format
    check (public_id ~ '^RFD-[0-9]{8}-[0-9A-Z]{6}$'),
  constraint billing_refund_reason_check
    check (reason_code in ('duplicate_purchase', 'accidental_purchase',
                           'technical_issue', 'service_unavailable',
                           'billing_error', 'policy_review', 'other')),
  constraint billing_refund_status_check
    check (status in ('draft', 'pending_review', 'approved', 'rejected',
                      'external_action_required', 'completed', 'cancelled')),
  constraint billing_refund_note_len
    check (reason_note is null or length(reason_note) <= 500),
  constraint billing_refund_store_check
    check (store is null or store in ('app_store', 'play_store',
                                      'amazon', 'stripe', 'promotional')),
  constraint billing_refund_environment_check
    check (environment is null or environment in ('SANDBOX', 'PRODUCTION')),
  constraint billing_refund_external_action_check
    check (external_action_code is null
           or external_action_code in ('app_store_connect', 'play_console',
                                       'revenuecat_dashboard', 'other')),
  -- マスク済み参照は短く、記号を含めない（全文を入れさせない）。
  constraint billing_refund_reference_masked_format
    check (external_reference_masked is null
           or external_reference_masked ~ '^[A-Za-z0-9*\-]{1,24}$'),
  -- **申請者本人は承認者になれない**（DB でも担保する）。
  constraint billing_refund_no_self_approval
    check (reviewed_by is null or reviewed_by <> requested_by),
  constraint billing_refund_version_positive
    check (expected_version >= 1)
);

create index if not exists billing_refund_status_idx
  on public.billing_refund_requests(status, requested_at desc);
create index if not exists billing_refund_customer_idx
  on public.billing_refund_requests(customer_ref_id, requested_at desc);
create index if not exists billing_refund_ticket_idx
  on public.billing_refund_requests(support_ticket_id)
  where support_ticket_id is not null;

drop trigger if exists set_billing_refund_requests_updated_at
  on public.billing_refund_requests;
create trigger set_billing_refund_requests_updated_at
  before update on public.billing_refund_requests
  for each row execute function public.set_updated_at();

-- ------------------------------------------------------------
-- 6. billing_refund_events
--
-- 本文・メール・Receipt・注文 ID 全文を保存しない。
-- ------------------------------------------------------------
create table if not exists public.billing_refund_events (
  id uuid primary key default gen_random_uuid(),
  refund_request_id uuid not null
    references public.billing_refund_requests(id) on delete cascade,
  event_type text not null,
  from_status text,
  to_status text,
  actor_user_id uuid references auth.users(id) on delete set null,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),

  constraint billing_refund_events_type_check
    check (event_type in ('created', 'submitted', 'approved', 'rejected',
                          'external_action_marked', 'completed', 'cancelled',
                          'reconciled'))
);

create index if not exists billing_refund_events_request_idx
  on public.billing_refund_events(refund_request_id, created_at desc);

-- ------------------------------------------------------------
-- 7. RLS
--
-- SELECT だけポリシーを作る。INSERT / UPDATE / DELETE は作らない。
-- ------------------------------------------------------------
alter table public.billing_customer_refs enable row level security;
alter table public.billing_reconciliation_runs enable row level security;
alter table public.billing_refund_requests enable row level security;
alter table public.billing_refund_events enable row level security;

drop policy if exists "billing_customer_refs_select_ops"
  on public.billing_customer_refs;
create policy "billing_customer_refs_select_ops"
  on public.billing_customer_refs
  for select
  using (public.has_admin_permission('billing.read'));

drop policy if exists "billing_reconciliation_runs_select_ops"
  on public.billing_reconciliation_runs;
create policy "billing_reconciliation_runs_select_ops"
  on public.billing_reconciliation_runs
  for select
  using (public.has_admin_permission('billing.read'));

drop policy if exists "billing_refund_requests_select_ops"
  on public.billing_refund_requests;
create policy "billing_refund_requests_select_ops"
  on public.billing_refund_requests
  for select
  using (public.has_admin_permission('billing.read')
         or public.has_admin_permission('refund.request'));

drop policy if exists "billing_refund_events_select_ops"
  on public.billing_refund_events;
create policy "billing_refund_events_select_ops"
  on public.billing_refund_events
  for select
  using (public.has_admin_permission('billing.read')
         or public.has_admin_permission('refund.request'));

revoke all on table public.billing_customer_refs
  from public, anon, authenticated;
revoke all on table public.billing_reconciliation_runs
  from public, anon, authenticated;
revoke all on table public.billing_refund_requests
  from public, anon, authenticated;
revoke all on table public.billing_refund_events
  from public, anon, authenticated;

grant select on table public.billing_customer_refs to authenticated;
grant select on table public.billing_reconciliation_runs to authenticated;
grant select on table public.billing_refund_requests to authenticated;
grant select on table public.billing_refund_events to authenticated;

grant select, insert on table public.billing_customer_refs to service_role;
grant select, insert, update on table public.billing_reconciliation_runs
  to service_role;
grant select, insert, update on table public.billing_refund_requests
  to service_role;
grant select, insert on table public.billing_refund_events to service_role;

-- ------------------------------------------------------------
-- 8. 共通ヘルパー
-- ------------------------------------------------------------
create or replace function public.billing_require(p_permission_key text)
returns void
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.has_admin_permission(p_permission_key) then
    raise exception 'billing permission denied' using errcode = '42501';
  end if;
end;
$$;

revoke all on function public.billing_require(text)
  from public, anon, authenticated;
grant execute on function public.billing_require(text) to service_role;

-- customer_ref から user_id をサーバー側で解決する。
-- **画面から user_id を受け取らない**ための入口。
create or replace function public.billing_resolve_user(p_customer_ref text)
returns uuid
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_user_id uuid;
begin
  select user_id into v_user_id from public.billing_customer_refs
  where customer_ref = p_customer_ref;
  if v_user_id is null then
    raise exception 'OPS_BILLING_CUSTOMER_NOT_FOUND' using errcode = 'P0002';
  end if;
  return v_user_id;
end;
$$;

revoke all on function public.billing_resolve_user(text)
  from public, anon, authenticated;
grant execute on function public.billing_resolve_user(text) to service_role;

-- 契約不整合の検知（§5）。**価格・通貨は扱わない。**
create or replace function public.billing_difference_codes(p_user_id uuid)
returns text[]
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_plan text;
  v_source text;
  v_sub public.subscriptions%rowtype;
  v_codes text[] := '{}';
  v_active boolean;
  v_webhook_bad integer;
begin
  select plan, plan_source into v_plan, v_source
  from public.users where id = p_user_id;

  select * into v_sub from public.subscriptions where user_id = p_user_id;

  -- 期限内かどうか。will_renew = false でも期限内なら正常。
  v_active := v_sub.status = 'active'
    and (v_sub.premium_expires_at is null or v_sub.premium_expires_at > now());

  if v_source is not null and v_source in ('admin', 'promo') then
    -- Override は不整合ではなく「そういう運用」として表示する。
    v_codes := array_append(v_codes, 'PLAN_SOURCE_OVERRIDE');
  else
    if v_plan = 'premium' and v_sub.user_id is null then
      v_codes := array_append(v_codes,
        'PLAN_PREMIUM_WITHOUT_ACTIVE_SUBSCRIPTION');
    elsif v_plan = 'premium' and not v_active then
      v_codes := array_append(v_codes, 'SUBSCRIPTION_EXPIRED_BUT_PLAN_PREMIUM');
    elsif v_plan <> 'premium' and v_active then
      v_codes := array_append(v_codes, 'ACTIVE_SUBSCRIPTION_BUT_PLAN_FREE');
    end if;
  end if;

  if v_sub.user_id is not null then
    if v_sub.billing_synced_at is null
       or v_sub.billing_synced_at < now() - interval '7 days' then
      v_codes := array_append(v_codes, 'REVENUECAT_SOURCE_STALE');
    end if;
    if v_sub.product_id is null then
      v_codes := array_append(v_codes, 'PRODUCT_ID_MISSING');
    end if;
    if v_sub.store is null then
      v_codes := array_append(v_codes, 'STORE_MISSING');
    end if;
    -- Sandbox と Production を混同しない。
    if v_sub.environment is not null and v_sub.environment = 'SANDBOX'
       and v_plan = 'premium' then
      v_codes := array_append(v_codes, 'ENVIRONMENT_MISMATCH');
    end if;
  end if;

  select count(*)::integer into v_webhook_bad
  from public.revenuecat_webhook_events
  where app_user_id = p_user_id::text
    and status in ('retry', 'failed_terminal');
  if v_webhook_bad > 0 then
    v_codes := array_append(v_codes, 'WEBHOOK_FAILED_OR_RETRYING');
  end if;

  return v_codes;
end;
$$;

revoke all on function public.billing_difference_codes(uuid)
  from public, anon, authenticated;
grant execute on function public.billing_difference_codes(uuid)
  to service_role;

-- 契約状態の安全な正規化スナップショット。
-- **メール・User UUID・Receipt・注文 ID を含めない。**
create or replace function public.billing_customer_snapshot(p_user_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'plan', u.plan,
    'planSource', u.plan_source,
    'subscriptionStatus', s.status,
    'store', s.store,
    'environment', s.environment,
    'productId', s.product_id,
    'entitlementId', s.entitlement_id,
    'willRenew', s.will_renew,
    'expiresAt', to_char(s.premium_expires_at at time zone 'utc',
                         'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'billingSyncedAt', to_char(s.billing_synced_at at time zone 'utc',
                               'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'lastBillingEventAt', to_char(s.last_billing_event_at at time zone 'utc',
                                  'YYYY-MM-DD"T"HH24:MI:SS"Z"')
  )
  from public.users u
  left join public.subscriptions s on s.user_id = u.id
  where u.id = p_user_id;
$$;

revoke all on function public.billing_customer_snapshot(uuid)
  from public, anon, authenticated;
grant execute on function public.billing_customer_snapshot(uuid)
  to service_role;

create or replace function public.generate_refund_public_id()
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_alphabet constant text := '0123456789ABCDEFGHIJKLMNOPQRSTUV';
  v_candidate text;
  v_suffix text;
  i integer;
begin
  for attempt in 1..10 loop
    v_suffix := '';
    for i in 1..6 loop
      v_suffix := v_suffix ||
        substr(v_alphabet, 1 + floor(random() * length(v_alphabet))::int, 1);
    end loop;
    v_candidate := 'RFD-' || to_char(now() at time zone 'utc', 'YYYYMMDD')
                   || '-' || v_suffix;
    if not exists (
      select 1 from public.billing_refund_requests where public_id = v_candidate
    ) then
      return v_candidate;
    end if;
  end loop;
  raise exception 'OPS_REFUND_UNEXPECTED' using errcode = '22023';
end;
$$;

revoke all on function public.generate_refund_public_id()
  from public, anon, authenticated;
grant execute on function public.generate_refund_public_id() to service_role;

-- 返金申請の状態遷移（DB で固定）。
create or replace function public.refund_transition_allowed(
  p_from text,
  p_to text
) returns boolean
language sql
immutable
set search_path = public
as $$
  select case p_from
    when 'draft'    then p_to in ('pending_review', 'cancelled')
    when 'pending_review'
                    then p_to in ('approved', 'rejected', 'cancelled')
    when 'approved' then p_to in ('external_action_required', 'cancelled')
    when 'external_action_required'
                    then p_to in ('completed', 'cancelled')
    -- 却下・完了・取消は終端。
    else false
  end;
$$;

revoke all on function public.refund_transition_allowed(text, text)
  from public, anon;
grant execute on function public.refund_transition_allowed(text, text)
  to authenticated;
grant execute on function public.refund_transition_allowed(text, text)
  to service_role;

-- 返金申請を取得して Optimistic Lock を確認する。
create or replace function public.refund_fetch_locked(
  p_public_id text,
  p_expected_version integer
) returns public.billing_refund_requests
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.billing_refund_requests%rowtype;
begin
  select * into v_row from public.billing_refund_requests
  where public_id = p_public_id for update;
  if not found then
    raise exception 'OPS_REFUND_NOT_FOUND' using errcode = 'P0002';
  end if;
  if p_expected_version is null
     or v_row.expected_version is distinct from p_expected_version then
    raise exception 'OPS_BILLING_VERSION_CONFLICT' using errcode = '40001';
  end if;
  return v_row;
end;
$$;

revoke all on function public.refund_fetch_locked(text, integer)
  from public, anon, authenticated;
grant execute on function public.refund_fetch_locked(text, integer)
  to service_role;

-- ------------------------------------------------------------
-- 9. Ops 参照 RPC
-- ------------------------------------------------------------
create or replace function public.get_ops_billing_summary()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  -- 価格・通貨を保存していないため MRR / LTV / 売上額は返さない。
  select case when public.has_admin_permission('billing.read') then
    jsonb_build_object(
      'activePremiumCount', (
        select count(*)::integer from public.subscriptions
        where status = 'active'
          and (premium_expires_at is null or premium_expires_at > now())),
      'expiringWithin7DaysCount', (
        select count(*)::integer from public.subscriptions
        where status = 'active'
          and premium_expires_at between now() and now() + interval '7 days'),
      'willNotRenewCount', (
        select count(*)::integer from public.subscriptions
        where status = 'active' and will_renew = false
          and (premium_expires_at is null or premium_expires_at > now())),
      'productionCount', (
        select count(*)::integer from public.subscriptions
        where environment = 'PRODUCTION'),
      'sandboxCount', (
        select count(*)::integer from public.subscriptions
        where environment = 'SANDBOX'),
      'staleSyncCount', (
        select count(*)::integer from public.subscriptions
        where billing_synced_at is null
           or billing_synced_at < now() - interval '7 days'),
      'webhookRetryCount', (
        select count(*)::integer from public.revenuecat_webhook_events
        where status = 'retry'),
      'webhookTerminalCount', (
        select count(*)::integer from public.revenuecat_webhook_events
        where status = 'failed_terminal'),
      'pendingRefundCount', (
        select count(*)::integer from public.billing_refund_requests
        where status = 'pending_review'),
      'externalActionCount', (
        select count(*)::integer from public.billing_refund_requests
        where status = 'external_action_required'),
      'generatedAt', to_char(now() at time zone 'utc',
                             'YYYY-MM-DD"T"HH24:MI:SS"Z"')
    )
  else null end;
$$;

revoke all on function public.get_ops_billing_summary() from public, anon;
grant execute on function public.get_ops_billing_summary() to authenticated;
grant execute on function public.get_ops_billing_summary() to service_role;

-- 契約一覧。**メール検索は作らない。User UUID を主表示しない。**
create or replace function public.get_ops_billing_customers(
  p_customer_ref text,
  p_status text,
  p_store text,
  p_environment text,
  p_mismatch_only boolean,
  p_limit integer,
  p_offset integer
) returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case when public.has_admin_permission('billing.read') then
    coalesce(jsonb_agg(row_to_json(t) order by t."billingSyncedAt" desc nulls last),
             '[]'::jsonb)
  else null end
  from (
    select r.customer_ref as "customerRef",
           u.plan,
           u.plan_source as "planSource",
           s.status as "subscriptionStatus",
           s.store,
           s.environment,
           s.product_id as "productId",
           s.will_renew as "willRenew",
           to_char(s.premium_expires_at at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "expiresAt",
           to_char(s.billing_synced_at at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "billingSyncedAt",
           public.billing_difference_codes(u.id) as "differenceCodes"
    from public.billing_customer_refs r
    join public.users u on u.id = r.user_id
    left join public.subscriptions s on s.user_id = r.user_id
    where (p_customer_ref is null or r.customer_ref = p_customer_ref)
      and (p_status is null or s.status = p_status)
      and (p_store is null or s.store = p_store)
      and (p_environment is null or s.environment = p_environment)
      and (coalesce(p_mismatch_only, false) = false
           or array_length(public.billing_difference_codes(u.id), 1) > 0)
    order by s.billing_synced_at desc nulls last
    limit greatest(1, least(coalesce(p_limit, 25), 100))
    offset greatest(0, coalesce(p_offset, 0))
  ) t;
$$;

revoke all on function public.get_ops_billing_customers(
  text, text, text, text, boolean, integer, integer) from public, anon;
grant execute on function public.get_ops_billing_customers(
  text, text, text, text, boolean, integer, integer) to authenticated;
grant execute on function public.get_ops_billing_customers(
  text, text, text, text, boolean, integer, integer) to service_role;

create or replace function public.get_ops_billing_customer(p_customer_ref text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_user_id uuid;
  v_ref_id uuid;
begin
  perform public.billing_require('billing.read');

  select r.user_id, r.id into v_user_id, v_ref_id
  from public.billing_customer_refs r
  where r.customer_ref = p_customer_ref;
  if v_user_id is null then
    raise exception 'OPS_BILLING_CUSTOMER_NOT_FOUND' using errcode = 'P0002';
  end if;

  return jsonb_build_object(
    'customerRef', p_customer_ref,
    'snapshot', public.billing_customer_snapshot(v_user_id),
    'differenceCodes', to_jsonb(public.billing_difference_codes(v_user_id)),
    -- Webhook 履歴。raw body・app_user_id 生値は返さない。
    'webhookEvents', coalesce((
      select jsonb_agg(jsonb_build_object(
        'eventType', e.event_type,
        'environment', e.environment,
        'status', e.status,
        'attemptCount', e.attempt_count,
        'errorCode', e.last_error_code,
        'receivedAt', to_char(e.received_at at time zone 'utc',
                              'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
        'lastAttemptAt', to_char(e.last_attempt_at at time zone 'utc',
                                 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
        'processedAt', to_char(e.processed_at at time zone 'utc',
                               'YYYY-MM-DD"T"HH24:MI:SS"Z"')
      ) order by e.received_at desc)
      from public.revenuecat_webhook_events e
      where e.app_user_id = v_user_id::text
      limit 50
    ), '[]'::jsonb),
    'reconciliationRuns', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', run.id,
        'reasonCode', run.reason_code,
        'status', run.status,
        'previewOnly', run.preview_only,
        'differenceCodes', to_jsonb(run.difference_codes),
        'providerResultCode', run.provider_result_code,
        'createdAt', to_char(run.created_at at time zone 'utc',
                             'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
        'completedAt', to_char(run.completed_at at time zone 'utc',
                               'YYYY-MM-DD"T"HH24:MI:SS"Z"')
      ) order by run.created_at desc)
      from public.billing_reconciliation_runs run
      where run.customer_ref_id = v_ref_id
      limit 20
    ), '[]'::jsonb),
    'refundRequests', coalesce((
      select jsonb_agg(jsonb_build_object(
        'publicId', f.public_id,
        'status', f.status,
        'reasonCode', f.reason_code,
        'requestedAt', to_char(f.requested_at at time zone 'utc',
                               'YYYY-MM-DD"T"HH24:MI:SS"Z"')
      ) order by f.requested_at desc)
      from public.billing_refund_requests f
      where f.customer_ref_id = v_ref_id
      limit 20
    ), '[]'::jsonb),
    'linkedTicketPublicIds', coalesce((
      select jsonb_agg(distinct t.public_id)
      from public.billing_refund_requests f
      join public.support_tickets t on t.id = f.support_ticket_id
      where f.customer_ref_id = v_ref_id
    ), '[]'::jsonb)
  );
end;
$$;

revoke all on function public.get_ops_billing_customer(text)
  from public, anon;
grant execute on function public.get_ops_billing_customer(text)
  to authenticated;
grant execute on function public.get_ops_billing_customer(text)
  to service_role;

-- Webhook イベント一覧。**raw app_user_id を返さず customer_ref に置き換える。**
create or replace function public.get_ops_billing_webhook_events(
  p_status text,
  p_environment text,
  p_limit integer,
  p_offset integer
) returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case when public.has_admin_permission('billing.read') then
    coalesce(jsonb_agg(row_to_json(t) order by t."receivedAt" desc), '[]'::jsonb)
  else null end
  from (
    select e.event_id as "eventId",
           e.event_type as "eventType",
           e.environment,
           e.status,
           e.attempt_count as "attemptCount",
           e.last_error_code as "errorCode",
           to_char(e.received_at at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "receivedAt",
           to_char(e.last_attempt_at at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "lastAttemptAt",
           to_char(e.next_attempt_at at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "nextAttemptAt",
           to_char(e.processed_at at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "processedAt",
           -- 生の app_user_id は返さない。参照 ID があればそれだけ。
           (select r.customer_ref from public.billing_customer_refs r
            where r.user_id::text = e.app_user_id) as "customerRef"
    from public.revenuecat_webhook_events e
    where (p_status is null or e.status = p_status)
      and (p_environment is null or e.environment = p_environment)
    order by e.received_at desc
    limit greatest(1, least(coalesce(p_limit, 50), 200))
    offset greatest(0, coalesce(p_offset, 0))
  ) t;
$$;

revoke all on function public.get_ops_billing_webhook_events(
  text, text, integer, integer) from public, anon;
grant execute on function public.get_ops_billing_webhook_events(
  text, text, integer, integer) to authenticated;
grant execute on function public.get_ops_billing_webhook_events(
  text, text, integer, integer) to service_role;

create or replace function public.get_ops_refund_requests(
  p_status text,
  p_customer_ref text,
  p_limit integer,
  p_offset integer
) returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case when public.has_admin_permission('billing.read')
              or public.has_admin_permission('refund.request') then
    coalesce(jsonb_agg(row_to_json(t) order by t."requestedAt" desc), '[]'::jsonb)
  else null end
  from (
    select f.public_id as "publicId",
           r.customer_ref as "customerRef",
           f.status,
           f.reason_code as "reasonCode",
           f.store,
           f.environment,
           f.expected_version as "version",
           to_char(f.requested_at at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "requestedAt",
           to_char(f.reviewed_at at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "reviewedAt",
           to_char(f.completed_at at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "completedAt",
           t2.public_id as "ticketPublicId"
    from public.billing_refund_requests f
    join public.billing_customer_refs r on r.id = f.customer_ref_id
    left join public.support_tickets t2 on t2.id = f.support_ticket_id
    where (p_status is null or f.status = p_status)
      and (p_customer_ref is null or r.customer_ref = p_customer_ref)
    order by f.requested_at desc
    limit greatest(1, least(coalesce(p_limit, 25), 100))
    offset greatest(0, coalesce(p_offset, 0))
  ) t;
$$;

revoke all on function public.get_ops_refund_requests(
  text, text, integer, integer) from public, anon;
grant execute on function public.get_ops_refund_requests(
  text, text, integer, integer) to authenticated;
grant execute on function public.get_ops_refund_requests(
  text, text, integer, integer) to service_role;

create or replace function public.get_ops_refund_request(p_public_id text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_row public.billing_refund_requests%rowtype;
  v_ref text;
  v_user_id uuid;
begin
  if not (public.has_admin_permission('billing.read')
          or public.has_admin_permission('refund.request')) then
    raise exception 'OPS_BILLING_FORBIDDEN' using errcode = '42501';
  end if;

  select * into v_row from public.billing_refund_requests
  where public_id = p_public_id;
  if not found then
    raise exception 'OPS_REFUND_NOT_FOUND' using errcode = 'P0002';
  end if;

  select r.customer_ref, r.user_id into v_ref, v_user_id
  from public.billing_customer_refs r where r.id = v_row.customer_ref_id;

  return jsonb_build_object(
    'publicId', v_row.public_id,
    'customerRef', v_ref,
    'status', v_row.status,
    'reasonCode', v_row.reason_code,
    'reasonNote', v_row.reason_note,
    'store', v_row.store,
    'productId', v_row.product_id,
    'environment', v_row.environment,
    'externalActionCode', v_row.external_action_code,
    'externalReferenceMasked', v_row.external_reference_masked,
    'version', v_row.expected_version,
    -- 管理者 ID は先頭のみ表示する想定で、そのままは返さない。
    'requestedBy', left(v_row.requested_by::text, 8),
    'reviewedBy', left(v_row.reviewed_by::text, 8),
    'completedBy', left(v_row.completed_by::text, 8),
    'isOwnRequest', v_row.requested_by = auth.uid(),
    'requestedAt', to_char(v_row.requested_at at time zone 'utc',
                           'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'reviewedAt', to_char(v_row.reviewed_at at time zone 'utc',
                          'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'completedAt', to_char(v_row.completed_at at time zone 'utc',
                           'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'ticketPublicId', (select t.public_id from public.support_tickets t
                       where t.id = v_row.support_ticket_id),
    -- 完了後も plan は直接変更しない。再同期後の現在状態を別に見せる。
    'currentSnapshot', public.billing_customer_snapshot(v_user_id),
    'differenceCodes', to_jsonb(public.billing_difference_codes(v_user_id)),
    'events', coalesce((
      select jsonb_agg(jsonb_build_object(
        'eventType', ev.event_type,
        'fromStatus', ev.from_status,
        'toStatus', ev.to_status,
        'actor', left(ev.actor_user_id::text, 8),
        'metadata', ev.metadata,
        'createdAt', to_char(ev.created_at at time zone 'utc',
                             'YYYY-MM-DD"T"HH24:MI:SS"Z"')
      ) order by ev.created_at desc)
      from public.billing_refund_events ev
      where ev.refund_request_id = v_row.id
    ), '[]'::jsonb)
  );
end;
$$;

revoke all on function public.get_ops_refund_request(text) from public, anon;
grant execute on function public.get_ops_refund_request(text) to authenticated;
grant execute on function public.get_ops_refund_request(text) to service_role;

-- ------------------------------------------------------------
-- 10. 返金申請の書き込み RPC
--
-- **すべて AAL2 + Permission + Optimistic Lock。**
-- plan を変更する経路は 1 つも作らない。
-- ------------------------------------------------------------
create or replace function public.create_ops_refund_request(
  p_customer_ref text,
  p_ticket_public_id text,
  p_reason_code text,
  p_reason_note text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ref_id uuid;
  v_user_id uuid;
  v_ticket_id uuid;
  v_public_id text;
  v_id uuid;
  v_sub public.subscriptions%rowtype;
begin
  perform public.billing_require('refund.request');

  if p_reason_note is not null and length(p_reason_note) > 500 then
    raise exception 'OPS_REFUND_UNEXPECTED' using errcode = '22023';
  end if;

  select r.id, r.user_id into v_ref_id, v_user_id
  from public.billing_customer_refs r where r.customer_ref = p_customer_ref;
  if v_ref_id is null then
    raise exception 'OPS_BILLING_CUSTOMER_NOT_FOUND' using errcode = 'P0002';
  end if;

  -- Ticket は public_id で紐づける（本文はコピーしない）。
  if p_ticket_public_id is not null then
    select id into v_ticket_id from public.support_tickets
    where public_id = p_ticket_public_id;
  end if;

  -- store / product_id / environment は **現在の契約から引き写す**
  -- （画面からの自由入力を受け取らない）。
  select * into v_sub from public.subscriptions where user_id = v_user_id;

  v_public_id := public.generate_refund_public_id();

  insert into public.billing_refund_requests (
    public_id, customer_ref_id, support_ticket_id, store, product_id,
    environment, reason_code, reason_note, status, requested_by
  ) values (
    v_public_id, v_ref_id, v_ticket_id, v_sub.store, v_sub.product_id,
    v_sub.environment, p_reason_code, p_reason_note, 'draft', auth.uid()
  )
  returning id into v_id;

  insert into public.billing_refund_events (
    refund_request_id, event_type, to_status, actor_user_id, metadata
  ) values (v_id, 'created', 'draft', auth.uid(),
            jsonb_build_object('reasonCode', p_reason_code));

  -- 監査ログ: 本文・メール・Receipt は入れない。
  perform public.log_admin_audit(
    'refund.request_created', 'success', 'billing_refund_requests',
    v_public_id, null, null,
    jsonb_build_object('customerRef', p_customer_ref,
                       'reasonCode', p_reason_code,
                       'noteLength', coalesce(length(p_reason_note), 0)),
    null, null);

  return jsonb_build_object('publicId', v_public_id, 'version', 1);
end;
$$;

revoke all on function public.create_ops_refund_request(
  text, text, text, text) from public, anon;
grant execute on function public.create_ops_refund_request(
  text, text, text, text) to authenticated;
grant execute on function public.create_ops_refund_request(
  text, text, text, text) to service_role;

-- 状態遷移の共通処理。
create or replace function public.refund_apply_transition(
  p_public_id text,
  p_expected_version integer,
  p_to_status text,
  p_event_type text,
  p_audit_action text,
  p_metadata jsonb
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.billing_refund_requests%rowtype;
  v_version integer;
  v_ref text;
begin
  v_row := public.refund_fetch_locked(p_public_id, p_expected_version);

  if not public.refund_transition_allowed(v_row.status, p_to_status) then
    raise exception 'OPS_REFUND_INVALID_TRANSITION' using errcode = '22023';
  end if;

  update public.billing_refund_requests
  set status = p_to_status,
      expected_version = expected_version + 1
  where id = v_row.id
  returning expected_version into v_version;

  insert into public.billing_refund_events (
    refund_request_id, event_type, from_status, to_status, actor_user_id,
    metadata
  ) values (v_row.id, p_event_type, v_row.status, p_to_status, auth.uid(),
            coalesce(p_metadata, '{}'::jsonb));

  select r.customer_ref into v_ref from public.billing_customer_refs r
  where r.id = v_row.customer_ref_id;

  perform public.log_admin_audit(
    p_audit_action, 'success', 'billing_refund_requests', p_public_id,
    null,
    jsonb_build_object('status', v_row.status),
    jsonb_build_object('status', p_to_status, 'customerRef', v_ref)
      || coalesce(p_metadata, '{}'::jsonb),
    null, null);

  return jsonb_build_object('status', p_to_status, 'version', v_version);
end;
$$;

revoke all on function public.refund_apply_transition(
  text, integer, text, text, text, jsonb) from public, anon, authenticated;
grant execute on function public.refund_apply_transition(
  text, integer, text, text, text, jsonb) to service_role;

create or replace function public.submit_ops_refund_request(
  p_public_id text,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.billing_require('refund.request');
  return public.refund_apply_transition(
    p_public_id, p_expected_version, 'pending_review', 'submitted',
    'refund.request_submitted', '{}'::jsonb);
end;
$$;

revoke all on function public.submit_ops_refund_request(text, integer)
  from public, anon;
grant execute on function public.submit_ops_refund_request(text, integer)
  to authenticated;
grant execute on function public.submit_ops_refund_request(text, integer)
  to service_role;

-- 承認。**申請者本人は承認できない。承認は返金の実行ではない。**
create or replace function public.approve_ops_refund_request(
  p_public_id text,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.billing_refund_requests%rowtype;
  v_result jsonb;
begin
  perform public.billing_require('refund.approve');

  select * into v_row from public.billing_refund_requests
  where public_id = p_public_id;
  if not found then
    raise exception 'OPS_REFUND_NOT_FOUND' using errcode = 'P0002';
  end if;

  -- 自己承認の禁止（CHECK 制約に加えてここでも明示的に弾く）。
  if v_row.requested_by = auth.uid() then
    raise exception 'OPS_REFUND_SELF_APPROVAL_FORBIDDEN' using errcode = '42501';
  end if;

  v_result := public.refund_apply_transition(
    p_public_id, p_expected_version, 'approved', 'approved',
    'refund.approved', '{}'::jsonb);

  update public.billing_refund_requests
  set reviewed_by = auth.uid(), reviewed_at = now()
  where public_id = p_public_id;

  return v_result;
end;
$$;

revoke all on function public.approve_ops_refund_request(text, integer)
  from public, anon;
grant execute on function public.approve_ops_refund_request(text, integer)
  to authenticated;
grant execute on function public.approve_ops_refund_request(text, integer)
  to service_role;

create or replace function public.reject_ops_refund_request(
  p_public_id text,
  p_reason_code text,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.billing_refund_requests%rowtype;
  v_result jsonb;
begin
  perform public.billing_require('refund.approve');

  select * into v_row from public.billing_refund_requests
  where public_id = p_public_id;
  if not found then
    raise exception 'OPS_REFUND_NOT_FOUND' using errcode = 'P0002';
  end if;
  if v_row.requested_by = auth.uid() then
    raise exception 'OPS_REFUND_SELF_APPROVAL_FORBIDDEN' using errcode = '42501';
  end if;

  v_result := public.refund_apply_transition(
    p_public_id, p_expected_version, 'rejected', 'rejected',
    'refund.rejected', jsonb_build_object('reasonCode', p_reason_code));

  update public.billing_refund_requests
  set reviewed_by = auth.uid(), reviewed_at = now()
  where public_id = p_public_id;

  return v_result;
end;
$$;

revoke all on function public.reject_ops_refund_request(text, text, integer)
  from public, anon;
grant execute on function public.reject_ops_refund_request(text, text, integer)
  to authenticated;
grant execute on function public.reject_ops_refund_request(text, text, integer)
  to service_role;

-- 外部手続き待ちへ。**ここでは何も返金しない。**
create or replace function public.mark_ops_refund_external_action(
  p_public_id text,
  p_action_code text,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_result jsonb;
begin
  perform public.billing_require('refund.complete');

  if p_action_code not in ('app_store_connect', 'play_console',
                           'revenuecat_dashboard', 'other') then
    raise exception 'OPS_REFUND_UNEXPECTED' using errcode = '22023';
  end if;

  v_result := public.refund_apply_transition(
    p_public_id, p_expected_version, 'external_action_required',
    'external_action_marked', 'refund.external_action_marked',
    jsonb_build_object('actionCode', p_action_code));

  update public.billing_refund_requests
  set external_action_code = p_action_code
  where public_id = p_public_id;

  return v_result;
end;
$$;

revoke all on function public.mark_ops_refund_external_action(
  text, text, integer) from public, anon;
grant execute on function public.mark_ops_refund_external_action(
  text, text, integer) to authenticated;
grant execute on function public.mark_ops_refund_external_action(
  text, text, integer) to service_role;

-- 完了記録。**plan を直接変更しない。**
-- 実際の返金はストア側で行い、ここでは結果を記録するだけ。
create or replace function public.complete_ops_refund_request(
  p_public_id text,
  p_masked_reference text,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_result jsonb;
begin
  perform public.billing_require('refund.complete');

  -- 注文 ID 全文を入れさせない（短いマスク済み参照のみ）。
  if p_masked_reference is not null
     and p_masked_reference !~ '^[A-Za-z0-9*\-]{1,24}$' then
    raise exception 'OPS_REFUND_UNEXPECTED' using errcode = '22023';
  end if;

  v_result := public.refund_apply_transition(
    p_public_id, p_expected_version, 'completed', 'completed',
    'refund.completed',
    jsonb_build_object('hasReference', p_masked_reference is not null));

  update public.billing_refund_requests
  set completed_by = auth.uid(),
      completed_at = now(),
      external_reference_masked = p_masked_reference
  where public_id = p_public_id;

  return v_result;
end;
$$;

revoke all on function public.complete_ops_refund_request(
  text, text, integer) from public, anon;
grant execute on function public.complete_ops_refund_request(
  text, text, integer) to authenticated;
grant execute on function public.complete_ops_refund_request(
  text, text, integer) to service_role;

create or replace function public.cancel_ops_refund_request(
  p_public_id text,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.billing_require('refund.request');
  return public.refund_apply_transition(
    p_public_id, p_expected_version, 'cancelled', 'cancelled',
    'refund.cancelled', '{}'::jsonb);
end;
$$;

revoke all on function public.cancel_ops_refund_request(text, integer)
  from public, anon;
grant execute on function public.cancel_ops_refund_request(text, integer)
  to authenticated;
grant execute on function public.cancel_ops_refund_request(text, integer)
  to service_role;

-- ------------------------------------------------------------
-- 11. 再同期（Reconciliation）用 RPC
--
-- 実際の RevenueCat 呼び出しは Edge Function が行う。
-- ここは Rate Limit・Run 記録・前後比較だけを担当する。
-- **plan を引数で受け取らない**（強制変更の経路を作らない）。
-- ------------------------------------------------------------
create or replace function public.start_ops_reconciliation_run(
  p_customer_ref text,
  p_reason_code text,
  p_idempotency_key uuid,
  p_preview_only boolean
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ref_id uuid;
  v_user_id uuid;
  v_run_id uuid;
  v_existing public.billing_reconciliation_runs%rowtype;
  v_recent integer;
begin
  perform public.billing_require('billing.reconcile');

  select r.id, r.user_id into v_ref_id, v_user_id
  from public.billing_customer_refs r where r.customer_ref = p_customer_ref;
  if v_ref_id is null then
    raise exception 'OPS_BILLING_CUSTOMER_NOT_FOUND' using errcode = 'P0002';
  end if;

  -- 冪等: 同じ idempotency_key は同じ Run を返す。
  if p_idempotency_key is not null then
    select * into v_existing from public.billing_reconciliation_runs
    where idempotency_key = p_idempotency_key;
    if found then
      return jsonb_build_object('runId', v_existing.id,
                                'duplicate', true,
                                'userId', v_user_id);
    end if;
  end if;

  -- Rate Limit（同一 Customer: 5 分に 1 回）。preview は数えない。
  if coalesce(p_preview_only, false) = false then
    select count(*)::integer into v_recent
    from public.billing_reconciliation_runs
    where customer_ref_id = v_ref_id
      and preview_only = false
      and created_at > now() - interval '5 minutes';
    if v_recent > 0 then
      raise exception 'OPS_BILLING_RECONCILE_RATE_LIMITED'
        using errcode = '53400';
    end if;

    -- 管理者: 1 時間 30 回
    select count(*)::integer into v_recent
    from public.billing_reconciliation_runs
    where requested_by = auth.uid()
      and created_at > now() - interval '1 hour';
    if v_recent >= 30 then
      raise exception 'OPS_BILLING_RECONCILE_RATE_LIMITED'
        using errcode = '53400';
    end if;

    -- 全体: 1 日 500 回
    select count(*)::integer into v_recent
    from public.billing_reconciliation_runs
    where created_at > now() - interval '1 day';
    if v_recent >= 500 then
      raise exception 'OPS_BILLING_RECONCILE_RATE_LIMITED'
        using errcode = '53400';
    end if;
  end if;

  insert into public.billing_reconciliation_runs (
    customer_ref_id, requested_by, reason_code, status, idempotency_key,
    preview_only, before_snapshot, started_at
  ) values (
    v_ref_id, auth.uid(), p_reason_code, 'processing', p_idempotency_key,
    coalesce(p_preview_only, false),
    public.billing_customer_snapshot(v_user_id), now()
  )
  returning id into v_run_id;

  perform public.log_admin_audit(
    case when coalesce(p_preview_only, false)
         then 'billing.reconcile_previewed'
         else 'billing.reconcile_requested' end,
    'success', 'billing_reconciliation_runs', p_customer_ref, null, null,
    jsonb_build_object('reasonCode', p_reason_code,
                       'previewOnly', coalesce(p_preview_only, false)),
    null, null);

  return jsonb_build_object('runId', v_run_id, 'duplicate', false,
                            'userId', v_user_id);
end;
$$;

revoke all on function public.start_ops_reconciliation_run(
  text, text, uuid, boolean) from public, anon, authenticated;
grant execute on function public.start_ops_reconciliation_run(
  text, text, uuid, boolean) to service_role;

-- Run の完了記録。Provider 応答全文・Receipt は渡さない（固定コードのみ）。
create or replace function public.complete_ops_reconciliation_run(
  p_run_id uuid,
  p_status text,
  p_provider_result_code text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_run public.billing_reconciliation_runs%rowtype;
  v_user_id uuid;
  v_after jsonb;
  v_codes text[];
  v_ref text;
begin
  if p_status not in ('matched', 'corrected', 'no_subscription', 'retry',
                      'failed') then
    raise exception 'OPS_BILLING_UNEXPECTED' using errcode = '22023';
  end if;
  if p_provider_result_code is not null
     and p_provider_result_code !~ '^[a-z][a-z0-9_]{0,39}$' then
    raise exception 'OPS_BILLING_UNEXPECTED' using errcode = '22023';
  end if;

  select * into v_run from public.billing_reconciliation_runs
  where id = p_run_id for update;
  if not found then
    raise exception 'OPS_BILLING_CUSTOMER_NOT_FOUND' using errcode = 'P0002';
  end if;

  select r.user_id, r.customer_ref into v_user_id, v_ref
  from public.billing_customer_refs r where r.id = v_run.customer_ref_id;

  v_after := public.billing_customer_snapshot(v_user_id);
  v_codes := public.billing_difference_codes(v_user_id);

  update public.billing_reconciliation_runs
  set status = p_status,
      after_snapshot = v_after,
      difference_codes = v_codes,
      provider_result_code = p_provider_result_code,
      completed_at = now()
  where id = p_run_id;

  perform public.log_admin_audit(
    case when p_status in ('matched', 'corrected', 'no_subscription')
         then 'billing.reconcile_completed'
         else 'billing.reconcile_failed' end,
    'success', 'billing_reconciliation_runs', v_ref, null,
    v_run.before_snapshot, jsonb_build_object(
      'status', p_status,
      'differenceCodes', to_jsonb(v_codes),
      'providerResultCode', p_provider_result_code),
    null, null);

  return jsonb_build_object(
    'status', p_status,
    'afterSnapshot', v_after,
    'differenceCodes', to_jsonb(v_codes)
  );
end;
$$;

revoke all on function public.complete_ops_reconciliation_run(
  uuid, text, text) from public, anon, authenticated;
grant execute on function public.complete_ops_reconciliation_run(
  uuid, text, text) to service_role;

-- Ops 一覧用の Reconciliation 履歴。
create or replace function public.get_ops_billing_reconciliation_runs(
  p_customer_ref text,
  p_limit integer
) returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case when public.has_admin_permission('billing.read') then
    coalesce(jsonb_agg(row_to_json(t) order by t."createdAt" desc), '[]'::jsonb)
  else null end
  from (
    select run.id,
           r.customer_ref as "customerRef",
           run.reason_code as "reasonCode",
           run.status,
           run.preview_only as "previewOnly",
           to_jsonb(run.difference_codes) as "differenceCodes",
           run.provider_result_code as "providerResultCode",
           to_char(run.created_at at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "createdAt",
           to_char(run.completed_at at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "completedAt"
    from public.billing_reconciliation_runs run
    join public.billing_customer_refs r on r.id = run.customer_ref_id
    where (p_customer_ref is null or r.customer_ref = p_customer_ref)
    order by run.created_at desc
    limit greatest(1, least(coalesce(p_limit, 20), 100))
  ) t;
$$;

revoke all on function public.get_ops_billing_reconciliation_runs(
  text, integer) from public, anon;
grant execute on function public.get_ops_billing_reconciliation_runs(
  text, integer) to authenticated;
grant execute on function public.get_ops_billing_reconciliation_runs(
  text, integer) to service_role;

-- ------------------------------------------------------------
-- 12. 既存ユーザーへの customer_ref 付与（冪等）
--
-- 契約情報を持つユーザーにだけ先に振る。以降は Edge Function が必要時に作る。
-- ------------------------------------------------------------
insert into public.billing_customer_refs (user_id, customer_ref)
select s.user_id, public.generate_billing_customer_ref()
from public.subscriptions s
where not exists (
  select 1 from public.billing_customer_refs r where r.user_id = s.user_id
)
on conflict (user_id) do nothing;
