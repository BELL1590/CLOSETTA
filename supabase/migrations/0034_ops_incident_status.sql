-- =============================================================
-- CLOSETTA Phase OPS-4 : 障害管理・メンテナンス・公開ステータス
--
-- 監査で確認した最新番号 0033 の次として 0034 を採番した。
-- **既存 migration は書き換えない**（関数の create or replace のみ行う）。
--
-- 方針:
--   1. 公開文（public_message）と内部メモ（internal_note）を分離し、
--      利用者向け API で混ぜない
--   2. Public Snapshot に管理者情報・内部 Incident・内部メモを含めない
--   3. 本文の HTML・画像・外部 URL を DB の CHECK で拒否する
--   4. 状態遷移を DB 関数で固定する（任意遷移を許さない）
--   5. Optimistic Lock（expected_version）で他管理者の更新を上書きしない
--   6. 管理テーブルに INSERT / UPDATE / DELETE のブラウザ用ポリシーを作らない
--   7. 書き込みは security definer RPC のみ。AAL2 + incident.write を要求
--   8. 監査ログに本文全文・Token・メール・Secret を保存しない
--   9. **Incident から Push を自動送信しない**（通知は OPS-NOTIFY の
--      dryRun → テスト送信 → 二段階確認を必ず経由する）
--
-- 併せて Phase OPS-4 §1（OPS-3.1 表示補正）用に、
-- notification_jobs の終端状態を Ops へ返す集計 RPC を追加する。
-- 通知処理そのもの・冪等・Retry は変更しない。
--
-- 冪等に書く。
-- =============================================================

-- ------------------------------------------------------------
-- 1. service_components
-- ------------------------------------------------------------
create table if not exists public.service_components (
  id uuid primary key default gen_random_uuid(),
  component_key text unique not null,
  name text not null,
  description text,
  sort_order integer not null default 0,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  constraint service_components_key_format
    check (component_key ~ '^[a-z][a-z0-9_]{1,39}$'),
  constraint service_components_name_len
    check (length(name) between 1 and 40),
  constraint service_components_description_len
    check (description is null or length(description) <= 200)
);

create index if not exists service_components_sort_idx
  on public.service_components(sort_order, component_key);

drop trigger if exists set_service_components_updated_at
  on public.service_components;
create trigger set_service_components_updated_at
  before update on public.service_components
  for each row execute function public.set_updated_at();

-- 内部 Key と利用者向け名称を分離する（Key は画面へ出さない）。
insert into public.service_components (component_key, name, description, sort_order)
values
  ('app_general',        'アプリ全体',       'アプリの起動・基本操作',          10),
  ('authentication',     'ログイン',         'ログイン・アカウント',            20),
  ('email_otp',          'メール認証',       'メールでの認証コード',            30),
  ('google_sign_in',     'Googleログイン',   'Googleアカウントでのログイン',    40),
  ('apple_sign_in',      'Appleログイン',    'Appleアカウントでのログイン',     50),
  ('database',           'データ保存',       '登録内容の保存と読み込み',        60),
  ('storage_images',     '画像',             '写真のアップロードと表示',        70),
  ('item_registration',  'アイテム登録',     '服・小物の登録と編集',            80),
  ('ai_image_tagging',   'AI写真解析',       '写真からの自動タグ付け',          90),
  ('ai_outfit',          'AIコーデ提案',     'コーデの提案',                   100),
  ('weather',            '天気',             '天気・気温の取得',               110),
  ('billing',            'Premium・課金',    '購入と復元',                     120),
  ('ads',                '広告',             'リワード広告の表示',             130),
  ('push_notifications', '通知',             'お知らせ・リマインド通知',       140),
  ('faq',                'よくある質問',     'FAQ の表示',                     150),
  ('support_tickets',    'お問い合わせ',     '問い合わせの送受信',             160),
  ('ops_admin',          '運営管理',         '運営側の管理機能（利用者非公開）', 170)
on conflict (component_key) do update
  set name = excluded.name,
      description = excluded.description,
      sort_order = excluded.sort_order;

-- ------------------------------------------------------------
-- 2. service_incidents
-- ------------------------------------------------------------
create table if not exists public.service_incidents (
  id uuid primary key default gen_random_uuid(),
  public_id text unique not null,
  title text not null,
  summary text not null,
  severity text not null,
  status text not null default 'draft',
  visibility text not null default 'internal',
  incident_type text not null default 'incident',
  started_at timestamptz not null default now(),
  identified_at timestamptz,
  monitoring_at timestamptz,
  resolved_at timestamptz,
  cancelled_at timestamptz,
  scheduled_start_at timestamptz,
  scheduled_end_at timestamptz,
  banner_enabled boolean not null default false,
  banner_dismissible boolean not null default true,
  banner_priority integer not null default 0,
  -- 関連導線（任意 URL は持たせない。ID / key のみ）
  related_faq_slug text,
  related_ticket_label_key text,
  current_version integer not null default 1,
  created_by uuid not null references auth.users(id) on delete restrict,
  updated_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  constraint service_incidents_public_id_format
    check (public_id ~ '^INC-[0-9]{8}-[0-9A-Z]{6}$'),
  constraint service_incidents_title_len
    check (length(title) between 1 and 120),
  constraint service_incidents_summary_len
    check (length(summary) between 1 and 500),
  constraint service_incidents_severity_check
    check (severity in ('maintenance', 'minor', 'major', 'critical')),
  constraint service_incidents_status_check
    check (status in ('draft', 'scheduled', 'investigating', 'identified',
                      'monitoring', 'resolved', 'cancelled')),
  constraint service_incidents_visibility_check
    check (visibility in ('internal', 'public')),
  constraint service_incidents_type_check
    check (incident_type in ('incident', 'maintenance', 'degraded_performance')),
  constraint service_incidents_banner_priority_range
    check (banner_priority between 0 and 100),
  constraint service_incidents_version_positive
    check (current_version >= 1),
  -- メンテナンスの期間（start < end）。
  constraint service_incidents_schedule_order
    check (scheduled_start_at is null or scheduled_end_at is null
           or scheduled_start_at < scheduled_end_at),
  -- 関連 FAQ は slug 形式のみ。URL を入れさせない。
  constraint service_incidents_faq_slug_format
    check (related_faq_slug is null
           or related_faq_slug ~ '^[a-z0-9][a-z0-9-]{1,79}$'),
  constraint service_incidents_ticket_label_format
    check (related_ticket_label_key is null
           or related_ticket_label_key ~ '^[a-z0-9][a-z0-9_-]{1,39}$')
);

create index if not exists service_incidents_status_idx
  on public.service_incidents(status, started_at desc);
create index if not exists service_incidents_public_idx
  on public.service_incidents(visibility, status, started_at desc);
create index if not exists service_incidents_scheduled_idx
  on public.service_incidents(scheduled_start_at)
  where status = 'scheduled';

drop trigger if exists set_service_incidents_updated_at
  on public.service_incidents;
create trigger set_service_incidents_updated_at
  before update on public.service_incidents
  for each row execute function public.set_updated_at();

-- ------------------------------------------------------------
-- 3. incident_components
-- ------------------------------------------------------------
create table if not exists public.incident_components (
  incident_id uuid not null
    references public.service_incidents(id) on delete cascade,
  component_id uuid not null
    references public.service_components(id) on delete restrict,
  impact text not null,
  created_at timestamptz not null default now(),
  primary key (incident_id, component_id),

  constraint incident_components_impact_check
    check (impact in ('operational', 'degraded', 'partial_outage',
                      'major_outage', 'maintenance'))
);

create index if not exists incident_components_component_idx
  on public.incident_components(component_id);

-- ------------------------------------------------------------
-- 4. incident_updates
--
-- **公開文と内部メモを同じ行に持つが、利用者向け API は
-- public_message だけを返す**（internal_note は絶対に返さない）。
-- ------------------------------------------------------------
create table if not exists public.incident_updates (
  id uuid primary key default gen_random_uuid(),
  incident_id uuid not null
    references public.service_incidents(id) on delete cascade,
  version integer not null,
  status text not null,
  public_message text,
  internal_note text,
  is_public boolean not null default false,
  created_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),

  unique (incident_id, version),
  constraint incident_updates_status_check
    check (status in ('draft', 'scheduled', 'investigating', 'identified',
                      'monitoring', 'resolved', 'cancelled')),
  constraint incident_updates_public_message_len
    check (public_message is null
           or length(public_message) between 1 and 2000),
  constraint incident_updates_internal_note_len
    check (internal_note is null or length(internal_note) <= 4000),
  -- 公開するなら本文が必要。
  constraint incident_updates_public_requires_message
    check (not is_public or public_message is not null),
  constraint incident_updates_version_positive
    check (version >= 1)
);

create index if not exists incident_updates_incident_idx
  on public.incident_updates(incident_id, version desc);
create index if not exists incident_updates_public_idx
  on public.incident_updates(incident_id, created_at)
  where is_public;

-- ------------------------------------------------------------
-- 5. incident_events（機械的な履歴）
--
-- 本文全文・メール・Token・Secret は保存しない。
-- ------------------------------------------------------------
create table if not exists public.incident_events (
  id uuid primary key default gen_random_uuid(),
  incident_id uuid not null
    references public.service_incidents(id) on delete cascade,
  event_type text not null,
  before_value jsonb,
  after_value jsonb,
  actor_user_id uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),

  constraint incident_events_type_check
    check (event_type in ('created', 'updated', 'published', 'update_added',
                          'internal_note_added', 'status_changed',
                          'components_changed', 'banner_changed',
                          'scheduled', 'schedule_overdue', 'resolved',
                          'reopened', 'cancelled', 'snapshot_rebuilt'))
);

create index if not exists incident_events_incident_idx
  on public.incident_events(incident_id, created_at desc);

-- ------------------------------------------------------------
-- 6. public_status_snapshots
-- ------------------------------------------------------------
create sequence if not exists public.status_snapshot_version_seq
  as bigint start 1;

create table if not exists public.public_status_snapshots (
  id uuid primary key default gen_random_uuid(),
  snapshot_version bigint unique not null,
  payload jsonb not null,
  checksum text not null,
  incident_count integer not null default 0,
  active_incident_count integer not null default 0,
  created_at timestamptz not null default now(),

  -- 1MB 上限（実装指示書 §10 / §13）。
  constraint public_status_snapshots_size
    check (pg_column_size(payload) <= 1048576)
);

create index if not exists public_status_snapshots_latest_idx
  on public.public_status_snapshots(snapshot_version desc);

-- ------------------------------------------------------------
-- 7. RLS
--
-- Ops の閲覧だけ SELECT ポリシーを作る。
-- INSERT / UPDATE / DELETE のポリシーは作らない。
-- Public Snapshot は **Flutter から直接 SELECT させない**（ポリシー無し）。
-- ------------------------------------------------------------
alter table public.service_components enable row level security;
alter table public.service_incidents enable row level security;
alter table public.incident_components enable row level security;
alter table public.incident_updates enable row level security;
alter table public.incident_events enable row level security;
alter table public.public_status_snapshots enable row level security;

drop policy if exists "service_components_select_ops"
  on public.service_components;
create policy "service_components_select_ops" on public.service_components
  for select
  using (public.has_admin_permission('incident.read'));

drop policy if exists "service_incidents_select_ops" on public.service_incidents;
create policy "service_incidents_select_ops" on public.service_incidents
  for select
  using (public.has_admin_permission('incident.read'));

drop policy if exists "incident_components_select_ops"
  on public.incident_components;
create policy "incident_components_select_ops" on public.incident_components
  for select
  using (public.has_admin_permission('incident.read'));

drop policy if exists "incident_updates_select_ops" on public.incident_updates;
create policy "incident_updates_select_ops" on public.incident_updates
  for select
  using (public.has_admin_permission('incident.read'));

drop policy if exists "incident_events_select_ops" on public.incident_events;
create policy "incident_events_select_ops" on public.incident_events
  for select
  using (public.has_admin_permission('incident.read'));

-- public_status_snapshots にはポリシーを作らない（RPC 経由のみ）。

revoke all on table public.service_components from public, anon, authenticated;
revoke all on table public.service_incidents from public, anon, authenticated;
revoke all on table public.incident_components from public, anon, authenticated;
revoke all on table public.incident_updates from public, anon, authenticated;
revoke all on table public.incident_events from public, anon, authenticated;
revoke all on table public.public_status_snapshots
  from public, anon, authenticated;

grant select on table public.service_components to authenticated;
grant select on table public.service_incidents to authenticated;
grant select on table public.incident_components to authenticated;
grant select on table public.incident_updates to authenticated;
grant select on table public.incident_events to authenticated;

grant select, insert, update, delete on table public.service_components
  to service_role;
grant select, insert, update on table public.service_incidents to service_role;
grant select, insert, delete on table public.incident_components to service_role;
grant select, insert on table public.incident_updates to service_role;
grant select, insert on table public.incident_events to service_role;
grant select, insert on table public.public_status_snapshots to service_role;

-- ------------------------------------------------------------
-- 8. 共通ヘルパー
-- ------------------------------------------------------------

-- incident.read / incident.write を要求する（AAL2 込み・0028）。
create or replace function public.incident_require(p_permission_key text)
returns void
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.has_admin_permission(p_permission_key) then
    raise exception 'incident permission denied' using errcode = '42501';
  end if;
end;
$$;

revoke all on function public.incident_require(text)
  from public, anon, authenticated;
grant execute on function public.incident_require(text) to service_role;

-- 本文の HTML・画像・外部 URL を拒否する。
create or replace function public.incident_assert_safe_text(p_text text)
returns void
language plpgsql
immutable
set search_path = public
as $$
begin
  if p_text is null then
    return;
  end if;
  if p_text ~ '<[A-Za-z!/]' then
    raise exception 'INCIDENT_INVALID_CONTENT' using errcode = '22023';
  end if;
  if p_text ~* '(https?://|www\.|data:|javascript:)' then
    raise exception 'INCIDENT_INVALID_CONTENT' using errcode = '22023';
  end if;
  if p_text ~ '!\[' then
    raise exception 'INCIDENT_INVALID_CONTENT' using errcode = '22023';
  end if;
end;
$$;

revoke all on function public.incident_assert_safe_text(text)
  from public, anon, authenticated;
grant execute on function public.incident_assert_safe_text(text)
  to service_role;

-- public_id の生成（INC-YYYYMMDD-XXXXXX）。
create or replace function public.generate_incident_public_id()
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
    v_candidate := 'INC-' || to_char(now() at time zone 'utc', 'YYYYMMDD')
                   || '-' || v_suffix;
    if not exists (
      select 1 from public.service_incidents where public_id = v_candidate
    ) then
      return v_candidate;
    end if;
  end loop;
  raise exception 'INCIDENT_UNEXPECTED' using errcode = '22023';
end;
$$;

revoke all on function public.generate_incident_public_id()
  from public, anon, authenticated;
grant execute on function public.generate_incident_public_id() to service_role;

-- 状態遷移表（DB で固定する）。
create or replace function public.incident_transition_allowed(
  p_from text,
  p_to text
) returns boolean
language sql
immutable
set search_path = public
as $$
  select case p_from
    when 'draft'         then p_to in ('investigating', 'scheduled', 'cancelled')
    when 'scheduled'     then p_to in ('investigating', 'cancelled', 'resolved')
    when 'investigating' then p_to in ('identified', 'monitoring', 'resolved',
                                       'cancelled')
    when 'identified'    then p_to in ('investigating', 'monitoring', 'resolved')
    when 'monitoring'    then p_to in ('investigating', 'resolved')
    -- 再発（明示確認は Ops 側の確認入力で担保する）
    when 'resolved'      then p_to in ('investigating')
    -- 取消からの復帰
    when 'cancelled'     then p_to in ('draft')
    else false
  end;
$$;

revoke all on function public.incident_transition_allowed(text, text)
  from public, anon;
grant execute on function public.incident_transition_allowed(text, text)
  to authenticated;
grant execute on function public.incident_transition_allowed(text, text)
  to service_role;

-- Optimistic Lock。
create or replace function public.incident_assert_version(
  p_incident public.service_incidents,
  p_expected_version integer
) returns void
language plpgsql
immutable
set search_path = public
as $$
begin
  if p_expected_version is null
     or p_incident.current_version is distinct from p_expected_version then
    raise exception 'INCIDENT_VERSION_CONFLICT' using errcode = '40001';
  end if;
end;
$$;

revoke all on function public.incident_assert_version(
  public.service_incidents, integer) from public, anon, authenticated;
grant execute on function public.incident_assert_version(
  public.service_incidents, integer) to service_role;

-- 対象 Incident を取得する（無ければ P0002）。
create or replace function public.incident_fetch(p_incident_id uuid)
returns public.service_incidents
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_incident public.service_incidents%rowtype;
begin
  select * into v_incident from public.service_incidents
  where id = p_incident_id;
  if not found then
    raise exception 'INCIDENT_NOT_FOUND' using errcode = 'P0002';
  end if;
  return v_incident;
end;
$$;

revoke all on function public.incident_fetch(uuid)
  from public, anon, authenticated;
grant execute on function public.incident_fetch(uuid) to service_role;

-- メンテナンス期間の検証（start < end / 最大 180 日先）。
create or replace function public.incident_assert_schedule(
  p_start timestamptz,
  p_end timestamptz
) returns void
language plpgsql
immutable
set search_path = public
as $$
begin
  if p_start is null and p_end is null then
    return;
  end if;
  if p_start is null or p_end is null then
    raise exception 'INCIDENT_INVALID_SCHEDULE' using errcode = '22023';
  end if;
  if p_start >= p_end then
    raise exception 'INCIDENT_INVALID_SCHEDULE' using errcode = '22023';
  end if;
  if p_start > now() + interval '180 days' then
    raise exception 'INCIDENT_INVALID_SCHEDULE' using errcode = '22023';
  end if;
end;
$$;

revoke all on function public.incident_assert_schedule(
  timestamptz, timestamptz) from public, anon, authenticated;
grant execute on function public.incident_assert_schedule(
  timestamptz, timestamptz) to service_role;

-- ------------------------------------------------------------
-- 9. Public Snapshot
-- ------------------------------------------------------------

-- 利用者向けの全体状態（内部 Key を出さない）。
create or replace function public.public_overall_status()
returns text
language sql
stable
security definer
set search_path = public
as $$
  select case
    when exists (
      select 1 from public.service_incidents
      where visibility = 'public' and severity = 'critical'
        and status in ('investigating', 'identified', 'monitoring')
    ) then 'major_outage'
    when exists (
      select 1 from public.service_incidents
      where visibility = 'public' and severity = 'major'
        and status in ('investigating', 'identified', 'monitoring')
    ) then 'partial_outage'
    when exists (
      select 1 from public.service_incidents
      where visibility = 'public' and incident_type = 'maintenance'
        and status in ('investigating', 'identified', 'monitoring')
    ) then 'maintenance'
    when exists (
      select 1 from public.service_incidents
      where visibility = 'public'
        and status in ('investigating', 'identified', 'monitoring')
    ) then 'degraded'
    else 'operational'
  end;
$$;

revoke all on function public.public_overall_status() from public, anon;
grant execute on function public.public_overall_status() to authenticated;
grant execute on function public.public_overall_status() to service_role;

-- Snapshot の payload を組み立てる。
--
-- **含めない**: internal な Incident / internal_note / created_by /
-- updated_by / Admin ID / Audit / Secret / Ops URL / Ticket ID / User 情報。
create or replace function public.build_public_status_payload()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'schemaVersion', 1,
    'generatedAt', to_char(now() at time zone 'utc',
                           'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'overallStatus', public.public_overall_status(),
    'components', coalesce((
      select jsonb_agg(jsonb_build_object(
        'key', c.component_key,
        'name', c.name,
        'description', c.description,
        'sortOrder', c.sort_order,
        'impact', coalesce((
          -- 進行中の公開 Incident のうち、最も重い影響を採用する。
          select ic.impact
          from public.incident_components ic
          join public.service_incidents si on si.id = ic.incident_id
          where ic.component_id = c.id
            and si.visibility = 'public'
            and si.status in ('investigating', 'identified', 'monitoring')
          order by case ic.impact
            when 'major_outage' then 4
            when 'partial_outage' then 3
            when 'degraded' then 2
            when 'maintenance' then 1
            else 0 end desc
          limit 1
        ), 'operational')
      ) order by c.sort_order, c.component_key)
      from public.service_components c
      where c.is_active
    ), '[]'::jsonb),
    'incidents', coalesce((
      select jsonb_agg(row_to_json(t) order by t."startedAt" desc)
      from (
        select si.public_id as "publicId",
               si.title,
               si.summary,
               si.severity,
               si.status,
               si.incident_type as "incidentType",
               si.banner_enabled as "bannerEnabled",
               si.banner_dismissible as "bannerDismissible",
               si.banner_priority as "bannerPriority",
               si.current_version as "version",
               si.related_faq_slug as "relatedFaqSlug",
               to_char(si.started_at at time zone 'utc',
                       'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "startedAt",
               to_char(si.resolved_at at time zone 'utc',
                       'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "resolvedAt",
               to_char(si.scheduled_start_at at time zone 'utc',
                       'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "scheduledStartAt",
               to_char(si.scheduled_end_at at time zone 'utc',
                       'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "scheduledEndAt",
               coalesce((
                 select jsonb_agg(c.component_key order by c.sort_order)
                 from public.incident_components ic
                 join public.service_components c on c.id = ic.component_id
                 where ic.incident_id = si.id
               ), '[]'::jsonb) as "componentKeys",
               coalesce((
                 -- **公開 Update だけ**。internal_note は含めない。
                 select jsonb_agg(jsonb_build_object(
                   'status', u.status,
                   'message', u.public_message,
                   'createdAt', to_char(u.created_at at time zone 'utc',
                                        'YYYY-MM-DD"T"HH24:MI:SS"Z"')
                 ) order by u.created_at)
                 from public.incident_updates u
                 where u.incident_id = si.id and u.is_public
                   and u.public_message is not null
               ), '[]'::jsonb) as "updates"
        from public.service_incidents si
        where si.visibility = 'public'
          and si.status in ('scheduled', 'investigating', 'identified',
                            'monitoring', 'resolved')
          -- 解決済みは直近 7 日分だけ残す。
          and (si.status <> 'resolved'
               or si.resolved_at > now() - interval '7 days')
        order by si.started_at desc
        limit 100
      ) t
    ), '[]'::jsonb)
  );
$$;

revoke all on function public.build_public_status_payload()
  from public, anon, authenticated;
grant execute on function public.build_public_status_payload() to service_role;

-- Snapshot を再生成する（追記のみ。過去 Snapshot は変更しない）。
create or replace function public.rebuild_public_status_snapshot()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_payload jsonb;
  v_version bigint;
  v_checksum text;
  v_count integer;
  v_active integer;
begin
  v_payload := public.build_public_status_payload();

  if pg_column_size(v_payload) > 1048576 then
    raise exception 'INCIDENT_SNAPSHOT_FAILED' using errcode = '22023';
  end if;

  v_version := nextval('public.status_snapshot_version_seq');
  v_payload := jsonb_set(v_payload, '{snapshotVersion}', to_jsonb(v_version));
  v_checksum := md5(v_payload::text);

  select count(*)::integer into v_count
  from public.service_incidents where visibility = 'public';
  select count(*)::integer into v_active
  from public.service_incidents
  where visibility = 'public'
    and status in ('scheduled', 'investigating', 'identified', 'monitoring');

  insert into public.public_status_snapshots (
    snapshot_version, payload, checksum, incident_count, active_incident_count
  ) values (v_version, v_payload, v_checksum, v_count, v_active);

  return jsonb_build_object(
    'snapshotVersion', v_version,
    'checksum', v_checksum,
    'incidentCount', v_count,
    'activeIncidentCount', v_active
  );
end;
$$;

revoke all on function public.rebuild_public_status_snapshot()
  from public, anon, authenticated;
grant execute on function public.rebuild_public_status_snapshot()
  to service_role;

-- 公開 Snapshot の取得（Edge Function からのみ）。
-- クライアントが持っている版と同じなら本文を返さない。
create or replace function public.get_public_status_snapshot(
  p_current_version bigint,
  p_checksum text
) returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_row public.public_status_snapshots%rowtype;
begin
  select * into v_row from public.public_status_snapshots
  order by snapshot_version desc limit 1;

  if not found then
    return jsonb_build_object('updated', false, 'snapshotVersion', 0);
  end if;

  if p_current_version is not null
     and p_current_version = v_row.snapshot_version
     and (p_checksum is null or p_checksum = v_row.checksum) then
    return jsonb_build_object('updated', false,
                              'snapshotVersion', v_row.snapshot_version);
  end if;

  return jsonb_build_object(
    'updated', true,
    'snapshot', v_row.payload,
    'checksum', v_row.checksum,
    'snapshotVersion', v_row.snapshot_version,
    'generatedAt', to_char(v_row.created_at at time zone 'utc',
                           'YYYY-MM-DD"T"HH24:MI:SS"Z"')
  );
end;
$$;

revoke all on function public.get_public_status_snapshot(bigint, text)
  from public, anon, authenticated;
grant execute on function public.get_public_status_snapshot(bigint, text)
  to service_role;

-- ------------------------------------------------------------
-- 10. Ops 参照 RPC
-- ------------------------------------------------------------
create or replace function public.get_ops_incident_summary()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case when public.has_admin_permission('incident.read') then
    jsonb_build_object(
      'activeCount', count(*) filter (
        where status in ('investigating', 'identified', 'monitoring'))::integer,
      'criticalCount', count(*) filter (
        where severity = 'critical'
          and status in ('investigating', 'identified', 'monitoring'))::integer,
      'majorCount', count(*) filter (
        where severity = 'major'
          and status in ('investigating', 'identified', 'monitoring'))::integer,
      'monitoringCount', count(*) filter (where status = 'monitoring')::integer,
      'scheduledCount', count(*) filter (where status = 'scheduled')::integer,
      'overdueCount', count(*) filter (
        where status = 'scheduled' and scheduled_end_at < now())::integer,
      'resolved24hCount', count(*) filter (
        where status = 'resolved'
          and resolved_at > now() - interval '24 hours')::integer,
      'bannerCount', count(*) filter (
        where banner_enabled and visibility = 'public'
          and status in ('scheduled', 'investigating', 'identified',
                         'monitoring'))::integer,
      'snapshotVersion', coalesce((
        select snapshot_version from public.public_status_snapshots
        order by snapshot_version desc limit 1), 0),
      'snapshotAt', (
        select to_char(created_at at time zone 'utc',
                       'YYYY-MM-DD"T"HH24:MI:SS"Z"')
        from public.public_status_snapshots
        order by snapshot_version desc limit 1),
      'generatedAt', to_char(now() at time zone 'utc',
                             'YYYY-MM-DD"T"HH24:MI:SS"Z"')
    )
  else null end
  from public.service_incidents;
$$;

revoke all on function public.get_ops_incident_summary() from public, anon;
grant execute on function public.get_ops_incident_summary() to authenticated;
grant execute on function public.get_ops_incident_summary() to service_role;

create or replace function public.get_ops_incident(p_incident_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_incident public.service_incidents%rowtype;
begin
  perform public.incident_require('incident.read');
  v_incident := public.incident_fetch(p_incident_id);

  return jsonb_build_object(
    'id', v_incident.id,
    'publicId', v_incident.public_id,
    'title', v_incident.title,
    'summary', v_incident.summary,
    'severity', v_incident.severity,
    'status', v_incident.status,
    'visibility', v_incident.visibility,
    'incidentType', v_incident.incident_type,
    'bannerEnabled', v_incident.banner_enabled,
    'bannerDismissible', v_incident.banner_dismissible,
    'bannerPriority', v_incident.banner_priority,
    'relatedFaqSlug', v_incident.related_faq_slug,
    'relatedTicketLabelKey', v_incident.related_ticket_label_key,
    'startedAt', to_char(v_incident.started_at at time zone 'utc',
                         'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'resolvedAt', to_char(v_incident.resolved_at at time zone 'utc',
                          'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'cancelledAt', to_char(v_incident.cancelled_at at time zone 'utc',
                           'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'scheduledStartAt', to_char(v_incident.scheduled_start_at at time zone 'utc',
                                'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'scheduledEndAt', to_char(v_incident.scheduled_end_at at time zone 'utc',
                              'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'createdAt', to_char(v_incident.created_at at time zone 'utc',
                         'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'updatedAt', to_char(v_incident.updated_at at time zone 'utc',
                         'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    -- Optimistic Lock の基準値。
    'version', v_incident.current_version,
    'componentKeys', coalesce((
      select jsonb_agg(jsonb_build_object(
        'key', c.component_key, 'name', c.name, 'impact', ic.impact)
        order by c.sort_order)
      from public.incident_components ic
      join public.service_components c on c.id = ic.component_id
      where ic.incident_id = v_incident.id
    ), '[]'::jsonb)
  );
end;
$$;

revoke all on function public.get_ops_incident(uuid) from public, anon;
grant execute on function public.get_ops_incident(uuid) to authenticated;
grant execute on function public.get_ops_incident(uuid) to service_role;

-- 時系列（公開 Update と内部メモを **明示的に分けて** 返す）。
-- これは Ops 専用 RPC であり、利用者向け API では使わない。
create or replace function public.get_ops_incident_timeline(p_incident_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  perform public.incident_require('incident.read');
  perform public.incident_fetch(p_incident_id);

  return jsonb_build_object(
    'updates', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', u.id,
        'version', u.version,
        'status', u.status,
        'isPublic', u.is_public,
        'publicMessage', u.public_message,
        'internalNote', u.internal_note,
        'createdAt', to_char(u.created_at at time zone 'utc',
                             'YYYY-MM-DD"T"HH24:MI:SS"Z"')
      ) order by u.version desc)
      from public.incident_updates u
      where u.incident_id = p_incident_id
    ), '[]'::jsonb),
    'events', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', e.id,
        'eventType', e.event_type,
        'beforeValue', e.before_value,
        'afterValue', e.after_value,
        'createdAt', to_char(e.created_at at time zone 'utc',
                             'YYYY-MM-DD"T"HH24:MI:SS"Z"')
      ) order by e.created_at desc)
      from public.incident_events e
      where e.incident_id = p_incident_id
    ), '[]'::jsonb)
  );
end;
$$;

revoke all on function public.get_ops_incident_timeline(uuid)
  from public, anon;
grant execute on function public.get_ops_incident_timeline(uuid)
  to authenticated;
grant execute on function public.get_ops_incident_timeline(uuid)
  to service_role;

create or replace function public.get_ops_component_status()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case when public.has_admin_permission('incident.read') then
    coalesce(jsonb_agg(row_to_json(t) order by t."sortOrder"), '[]'::jsonb)
  else null end
  from (
    select c.id,
           c.component_key as "componentKey",
           c.name,
           c.description,
           c.sort_order as "sortOrder",
           c.is_active as "isActive",
           (select count(*)::integer from public.incident_components ic
            where ic.component_id = c.id) as "usageCount",
           coalesce((
             select ic.impact
             from public.incident_components ic
             join public.service_incidents si on si.id = ic.incident_id
             where ic.component_id = c.id
               and si.status in ('investigating', 'identified', 'monitoring')
             order by case ic.impact
               when 'major_outage' then 4
               when 'partial_outage' then 3
               when 'degraded' then 2
               when 'maintenance' then 1
               else 0 end desc
             limit 1
           ), 'operational') as impact
    from public.service_components c
  ) t;
$$;

revoke all on function public.get_ops_component_status() from public, anon;
grant execute on function public.get_ops_component_status() to authenticated;
grant execute on function public.get_ops_component_status() to service_role;

-- ------------------------------------------------------------
-- 11. Ops 書き込み RPC（すべて incident.write + AAL2 + Optimistic Lock）
-- ------------------------------------------------------------

-- 作成・下書き保存。
create or replace function public.save_ops_incident_draft(
  p_incident_id uuid,
  p_title text,
  p_summary text,
  p_severity text,
  p_incident_type text,
  p_started_at timestamptz,
  p_scheduled_start_at timestamptz,
  p_scheduled_end_at timestamptz,
  p_related_faq_slug text,
  p_related_ticket_label_key text,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_incident public.service_incidents%rowtype;
  v_id uuid;
  v_version integer;
begin
  perform public.incident_require('incident.write');
  perform public.incident_assert_safe_text(p_title);
  perform public.incident_assert_safe_text(p_summary);
  perform public.incident_assert_schedule(p_scheduled_start_at,
                                          p_scheduled_end_at);

  if p_incident_id is null then
    insert into public.service_incidents (
      public_id, title, summary, severity, incident_type, started_at,
      scheduled_start_at, scheduled_end_at, related_faq_slug,
      related_ticket_label_key, created_by, updated_by
    ) values (
      public.generate_incident_public_id(), p_title, p_summary, p_severity,
      p_incident_type, coalesce(p_started_at, now()),
      p_scheduled_start_at, p_scheduled_end_at, p_related_faq_slug,
      p_related_ticket_label_key, auth.uid(), auth.uid()
    )
    returning id, current_version into v_id, v_version;

    insert into public.incident_events (
      incident_id, event_type, after_value, actor_user_id
    ) values (v_id, 'created',
              jsonb_build_object('severity', p_severity,
                                 'incidentType', p_incident_type),
              auth.uid());

    perform public.log_admin_audit(
      'incident.created', 'success', 'service_incidents',
      (select public_id from public.service_incidents where id = v_id),
      null, null,
      jsonb_build_object('severity', p_severity,
                         'incidentType', p_incident_type,
                         'titleLength', length(p_title),
                         'summaryLength', length(p_summary)),
      null, null);

    return jsonb_build_object('id', v_id, 'version', v_version);
  end if;

  v_incident := public.incident_fetch(p_incident_id);
  perform public.incident_assert_version(v_incident, p_expected_version);

  update public.service_incidents
  set title = p_title,
      summary = p_summary,
      severity = p_severity,
      incident_type = p_incident_type,
      started_at = coalesce(p_started_at, started_at),
      scheduled_start_at = p_scheduled_start_at,
      scheduled_end_at = p_scheduled_end_at,
      related_faq_slug = p_related_faq_slug,
      related_ticket_label_key = p_related_ticket_label_key,
      current_version = current_version + 1,
      updated_by = auth.uid()
  where id = v_incident.id
  returning current_version into v_version;

  insert into public.incident_events (
    incident_id, event_type, before_value, after_value, actor_user_id
  ) values (v_incident.id, 'updated',
            jsonb_build_object('severity', v_incident.severity),
            jsonb_build_object('severity', p_severity),
            auth.uid());

  perform public.log_admin_audit(
    'incident.updated', 'success', 'service_incidents', v_incident.public_id,
    null,
    jsonb_build_object('severity', v_incident.severity),
    jsonb_build_object('severity', p_severity,
                       'titleLength', length(p_title),
                       'summaryLength', length(p_summary)),
    null, null);

  return jsonb_build_object('id', v_incident.id, 'version', v_version);
end;
$$;

revoke all on function public.save_ops_incident_draft(
  uuid, text, text, text, text, timestamptz, timestamptz, timestamptz,
  text, text, integer) from public, anon;
grant execute on function public.save_ops_incident_draft(
  uuid, text, text, text, text, timestamptz, timestamptz, timestamptz,
  text, text, integer) to authenticated;
grant execute on function public.save_ops_incident_draft(
  uuid, text, text, text, text, timestamptz, timestamptz, timestamptz,
  text, text, integer) to service_role;

-- 公開 / 非公開の切り替え。**Push は送らない**（通知は OPS-NOTIFY 側で行う）。
create or replace function public.publish_ops_incident(
  p_incident_id uuid,
  p_visibility text,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_incident public.service_incidents%rowtype;
  v_version integer;
begin
  perform public.incident_require('incident.write');
  if p_visibility not in ('internal', 'public') then
    raise exception 'INCIDENT_INVALID_CONTENT' using errcode = '22023';
  end if;

  v_incident := public.incident_fetch(p_incident_id);
  perform public.incident_assert_version(v_incident, p_expected_version);

  update public.service_incidents
  set visibility = p_visibility,
      current_version = current_version + 1,
      updated_by = auth.uid()
  where id = v_incident.id
  returning current_version into v_version;

  insert into public.incident_events (
    incident_id, event_type, before_value, after_value, actor_user_id
  ) values (v_incident.id, 'published',
            jsonb_build_object('visibility', v_incident.visibility),
            jsonb_build_object('visibility', p_visibility),
            auth.uid());

  perform public.log_admin_audit(
    'incident.published', 'success', 'service_incidents',
    v_incident.public_id, null,
    jsonb_build_object('visibility', v_incident.visibility),
    jsonb_build_object('visibility', p_visibility), null, null);

  perform public.rebuild_public_status_snapshot();

  return jsonb_build_object('visibility', p_visibility, 'version', v_version);
end;
$$;

revoke all on function public.publish_ops_incident(uuid, text, integer)
  from public, anon;
grant execute on function public.publish_ops_incident(uuid, text, integer)
  to authenticated;
grant execute on function public.publish_ops_incident(uuid, text, integer)
  to service_role;

-- メンテナンス予約。
create or replace function public.schedule_ops_maintenance(
  p_incident_id uuid,
  p_scheduled_start_at timestamptz,
  p_scheduled_end_at timestamptz,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_incident public.service_incidents%rowtype;
  v_version integer;
begin
  perform public.incident_require('incident.write');
  perform public.incident_assert_schedule(p_scheduled_start_at,
                                          p_scheduled_end_at);
  if p_scheduled_start_at is null then
    raise exception 'INCIDENT_INVALID_SCHEDULE' using errcode = '22023';
  end if;

  v_incident := public.incident_fetch(p_incident_id);
  perform public.incident_assert_version(v_incident, p_expected_version);

  if not public.incident_transition_allowed(v_incident.status, 'scheduled') then
    raise exception 'INCIDENT_INVALID_TRANSITION' using errcode = '22023';
  end if;

  update public.service_incidents
  set status = 'scheduled',
      incident_type = 'maintenance',
      scheduled_start_at = p_scheduled_start_at,
      scheduled_end_at = p_scheduled_end_at,
      current_version = current_version + 1,
      updated_by = auth.uid()
  where id = v_incident.id
  returning current_version into v_version;

  insert into public.incident_events (
    incident_id, event_type, before_value, after_value, actor_user_id
  ) values (v_incident.id, 'scheduled',
            jsonb_build_object('status', v_incident.status),
            jsonb_build_object('status', 'scheduled'),
            auth.uid());

  perform public.log_admin_audit(
    'incident.status_changed', 'success', 'service_incidents',
    v_incident.public_id, null,
    jsonb_build_object('status', v_incident.status),
    jsonb_build_object('status', 'scheduled'), null, null);

  perform public.rebuild_public_status_snapshot();

  return jsonb_build_object('status', 'scheduled', 'version', v_version);
end;
$$;

revoke all on function public.schedule_ops_maintenance(
  uuid, timestamptz, timestamptz, integer) from public, anon;
grant execute on function public.schedule_ops_maintenance(
  uuid, timestamptz, timestamptz, integer) to authenticated;
grant execute on function public.schedule_ops_maintenance(
  uuid, timestamptz, timestamptz, integer) to service_role;

-- 時系列 Update の追加。
--
-- 公開文と内部メモは **別の引数**で受け取る。
-- 公開する場合は public_message が必須（DB の CHECK でも担保）。
create or replace function public.add_ops_incident_update(
  p_incident_id uuid,
  p_public_message text,
  p_internal_note text,
  p_is_public boolean,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_incident public.service_incidents%rowtype;
  v_version integer;
  v_update_version integer;
begin
  perform public.incident_require('incident.write');
  perform public.incident_assert_safe_text(p_public_message);
  perform public.incident_assert_safe_text(p_internal_note);

  if coalesce(p_is_public, false) and p_public_message is null then
    raise exception 'INCIDENT_INVALID_CONTENT' using errcode = '22023';
  end if;
  if p_public_message is null and p_internal_note is null then
    raise exception 'INCIDENT_INVALID_CONTENT' using errcode = '22023';
  end if;

  v_incident := public.incident_fetch(p_incident_id);
  perform public.incident_assert_version(v_incident, p_expected_version);

  -- Version は上書きしない（常に次の番号を採る）。
  select coalesce(max(version), 0) + 1 into v_update_version
  from public.incident_updates where incident_id = v_incident.id;

  insert into public.incident_updates (
    incident_id, version, status, public_message, internal_note,
    is_public, created_by
  ) values (
    v_incident.id, v_update_version, v_incident.status,
    p_public_message, p_internal_note, coalesce(p_is_public, false), auth.uid()
  );

  update public.service_incidents
  set current_version = current_version + 1,
      updated_by = auth.uid()
  where id = v_incident.id
  returning current_version into v_version;

  insert into public.incident_events (
    incident_id, event_type, after_value, actor_user_id
  ) values (
    v_incident.id,
    case when coalesce(p_is_public, false)
         then 'update_added' else 'internal_note_added' end,
    jsonb_build_object('updateVersion', v_update_version,
                       'isPublic', coalesce(p_is_public, false)),
    auth.uid());

  -- 監査ログには **文字数だけ**を残す（本文全文は残さない）。
  perform public.log_admin_audit(
    case when coalesce(p_is_public, false)
         then 'incident.update_published'
         else 'incident.internal_note_added' end,
    'success', 'service_incidents', v_incident.public_id, null, null,
    jsonb_build_object('updateVersion', v_update_version,
                       'isPublic', coalesce(p_is_public, false),
                       'publicMessageLength', coalesce(length(p_public_message), 0),
                       'internalNoteLength', coalesce(length(p_internal_note), 0)),
    null, null);

  if coalesce(p_is_public, false) then
    perform public.rebuild_public_status_snapshot();
  end if;

  return jsonb_build_object('updateVersion', v_update_version,
                            'version', v_version);
end;
$$;

revoke all on function public.add_ops_incident_update(
  uuid, text, text, boolean, integer) from public, anon;
grant execute on function public.add_ops_incident_update(
  uuid, text, text, boolean, integer) to authenticated;
grant execute on function public.add_ops_incident_update(
  uuid, text, text, boolean, integer) to service_role;

-- 状態変更（遷移表で固定）。
create or replace function public.change_ops_incident_status(
  p_incident_id uuid,
  p_status text,
  p_public_message text,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_incident public.service_incidents%rowtype;
  v_version integer;
  v_action text;
begin
  perform public.incident_require('incident.write');
  perform public.incident_assert_safe_text(p_public_message);

  v_incident := public.incident_fetch(p_incident_id);
  perform public.incident_assert_version(v_incident, p_expected_version);

  if not public.incident_transition_allowed(v_incident.status, p_status) then
    raise exception 'INCIDENT_INVALID_TRANSITION' using errcode = '22023';
  end if;

  -- 解決するときは公開 Update を必須にする（公開 Incident のみ）。
  if p_status = 'resolved' and v_incident.visibility = 'public'
     and p_public_message is null then
    raise exception 'INCIDENT_INVALID_CONTENT' using errcode = '22023';
  end if;

  update public.service_incidents
  set status = p_status,
      identified_at = case when p_status = 'identified'
                           then coalesce(identified_at, now())
                           else identified_at end,
      monitoring_at = case when p_status = 'monitoring'
                           then coalesce(monitoring_at, now())
                           else monitoring_at end,
      resolved_at = case when p_status = 'resolved' then now()
                         when p_status = 'investigating' then null
                         else resolved_at end,
      cancelled_at = case when p_status = 'cancelled' then now()
                          else cancelled_at end,
      -- 解決・取消では Banner を原則 OFF にする。
      banner_enabled = case when p_status in ('resolved', 'cancelled')
                            then false else banner_enabled end,
      current_version = current_version + 1,
      updated_by = auth.uid()
  where id = v_incident.id
  returning current_version into v_version;

  if p_public_message is not null then
    insert into public.incident_updates (
      incident_id, version, status, public_message, is_public, created_by
    ) values (
      v_incident.id,
      (select coalesce(max(version), 0) + 1 from public.incident_updates
       where incident_id = v_incident.id),
      p_status, p_public_message, v_incident.visibility = 'public', auth.uid()
    );
  end if;

  insert into public.incident_events (
    incident_id, event_type, before_value, after_value, actor_user_id
  ) values (
    v_incident.id,
    case p_status
      when 'resolved' then 'resolved'
      when 'cancelled' then 'cancelled'
      else case when v_incident.status = 'resolved'
                then 'reopened' else 'status_changed' end
    end,
    jsonb_build_object('status', v_incident.status),
    jsonb_build_object('status', p_status),
    auth.uid());

  v_action := case p_status
    when 'resolved' then 'incident.resolved'
    when 'cancelled' then 'incident.cancelled'
    else case when v_incident.status = 'resolved'
              then 'incident.reopened' else 'incident.status_changed' end
  end;

  perform public.log_admin_audit(
    v_action, 'success', 'service_incidents', v_incident.public_id, null,
    jsonb_build_object('status', v_incident.status),
    jsonb_build_object('status', p_status,
                       'publicMessageLength',
                       coalesce(length(p_public_message), 0)),
    null, null);

  perform public.rebuild_public_status_snapshot();

  return jsonb_build_object('status', p_status, 'version', v_version);
end;
$$;

revoke all on function public.change_ops_incident_status(
  uuid, text, text, integer) from public, anon;
grant execute on function public.change_ops_incident_status(
  uuid, text, text, integer) to authenticated;
grant execute on function public.change_ops_incident_status(
  uuid, text, text, integer) to service_role;

-- 影響コンポーネントの設定。
create or replace function public.set_ops_incident_components(
  p_incident_id uuid,
  p_component_keys text[],
  p_impacts text[],
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_incident public.service_incidents%rowtype;
  v_version integer;
  v_count integer;
  i integer;
begin
  perform public.incident_require('incident.write');

  v_incident := public.incident_fetch(p_incident_id);
  perform public.incident_assert_version(v_incident, p_expected_version);

  if p_component_keys is null or p_impacts is null
     or array_length(p_component_keys, 1) is distinct from
        array_length(p_impacts, 1) then
    raise exception 'INCIDENT_INVALID_CONTENT' using errcode = '22023';
  end if;

  delete from public.incident_components where incident_id = v_incident.id;

  if array_length(p_component_keys, 1) is not null then
    for i in 1..array_length(p_component_keys, 1) loop
      insert into public.incident_components (incident_id, component_id, impact)
      select v_incident.id, c.id, p_impacts[i]
      from public.service_components c
      where c.component_key = p_component_keys[i] and c.is_active
      on conflict (incident_id, component_id) do update set impact = excluded.impact;
    end loop;
  end if;

  select count(*)::integer into v_count
  from public.incident_components where incident_id = v_incident.id;

  update public.service_incidents
  set current_version = current_version + 1,
      updated_by = auth.uid()
  where id = v_incident.id
  returning current_version into v_version;

  insert into public.incident_events (
    incident_id, event_type, after_value, actor_user_id
  ) values (v_incident.id, 'components_changed',
            jsonb_build_object('componentKeys', to_jsonb(p_component_keys)),
            auth.uid());

  perform public.log_admin_audit(
    'incident.components_changed', 'success', 'service_incidents',
    v_incident.public_id, null, null,
    jsonb_build_object('componentKeys', to_jsonb(p_component_keys),
                       'count', v_count),
    null, null);

  perform public.rebuild_public_status_snapshot();

  return jsonb_build_object('count', v_count, 'version', v_version);
end;
$$;

revoke all on function public.set_ops_incident_components(
  uuid, text[], text[], integer) from public, anon;
grant execute on function public.set_ops_incident_components(
  uuid, text[], text[], integer) to authenticated;
grant execute on function public.set_ops_incident_components(
  uuid, text[], text[], integer) to service_role;

-- Banner 設定。**Push は送らない。**
create or replace function public.set_ops_incident_banner(
  p_incident_id uuid,
  p_banner_enabled boolean,
  p_banner_dismissible boolean,
  p_banner_priority integer,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_incident public.service_incidents%rowtype;
  v_version integer;
begin
  perform public.incident_require('incident.write');

  v_incident := public.incident_fetch(p_incident_id);
  perform public.incident_assert_version(v_incident, p_expected_version);

  if p_banner_priority is null or p_banner_priority < 0
     or p_banner_priority > 100 then
    raise exception 'INCIDENT_INVALID_CONTENT' using errcode = '22023';
  end if;

  update public.service_incidents
  set banner_enabled = coalesce(p_banner_enabled, false),
      banner_dismissible = coalesce(p_banner_dismissible, true),
      banner_priority = p_banner_priority,
      current_version = current_version + 1,
      updated_by = auth.uid()
  where id = v_incident.id
  returning current_version into v_version;

  insert into public.incident_events (
    incident_id, event_type, before_value, after_value, actor_user_id
  ) values (v_incident.id, 'banner_changed',
            jsonb_build_object('enabled', v_incident.banner_enabled),
            jsonb_build_object('enabled', coalesce(p_banner_enabled, false),
                               'dismissible',
                               coalesce(p_banner_dismissible, true),
                               'priority', p_banner_priority),
            auth.uid());

  perform public.log_admin_audit(
    'incident.banner_changed', 'success', 'service_incidents',
    v_incident.public_id, null,
    jsonb_build_object('enabled', v_incident.banner_enabled),
    jsonb_build_object('enabled', coalesce(p_banner_enabled, false),
                       'dismissible', coalesce(p_banner_dismissible, true),
                       'priority', p_banner_priority),
    null, null);

  perform public.rebuild_public_status_snapshot();

  return jsonb_build_object('version', v_version);
end;
$$;

revoke all on function public.set_ops_incident_banner(
  uuid, boolean, boolean, integer, integer) from public, anon;
grant execute on function public.set_ops_incident_banner(
  uuid, boolean, boolean, integer, integer) to authenticated;
grant execute on function public.set_ops_incident_banner(
  uuid, boolean, boolean, integer, integer) to service_role;

-- Component の登録・更新。Key は変更できない（新規時のみ指定）。
create or replace function public.save_ops_service_component(
  p_component_id uuid,
  p_component_key text,
  p_name text,
  p_description text,
  p_sort_order integer,
  p_is_active boolean
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
  v_usage integer;
begin
  perform public.incident_require('incident.write');
  perform public.incident_assert_safe_text(p_name);
  perform public.incident_assert_safe_text(p_description);

  if p_component_id is null then
    if p_component_key is null
       or p_component_key !~ '^[a-z][a-z0-9_]{1,39}$' then
      raise exception 'INCIDENT_INVALID_CONTENT' using errcode = '22023';
    end if;
    insert into public.service_components (
      component_key, name, description, sort_order, is_active
    ) values (
      p_component_key, p_name, p_description, coalesce(p_sort_order, 0),
      coalesce(p_is_active, true)
    )
    returning id into v_id;
  else
    -- Key は変更しない（更新対象から外す）。
    update public.service_components
    set name = p_name,
        description = p_description,
        sort_order = coalesce(p_sort_order, sort_order),
        is_active = coalesce(p_is_active, is_active)
    where id = p_component_id
    returning id into v_id;
    if v_id is null then
      raise exception 'INCIDENT_NOT_FOUND' using errcode = 'P0002';
    end if;

    -- 使用中の Component を無効化しようとした場合は拒否する。
    if coalesce(p_is_active, true) = false then
      select count(*)::integer into v_usage
      from public.incident_components ic
      join public.service_incidents si on si.id = ic.incident_id
      where ic.component_id = v_id
        and si.status in ('scheduled', 'investigating', 'identified',
                          'monitoring');
      if v_usage > 0 then
        raise exception 'INCIDENT_INVALID_CONTENT' using errcode = '22023';
      end if;
    end if;
  end if;

  perform public.log_admin_audit(
    'incident.components_changed', 'success', 'service_components',
    coalesce(p_component_key,
             (select component_key from public.service_components
              where id = v_id)),
    null, null,
    jsonb_build_object('isActive', coalesce(p_is_active, true),
                       'sortOrder', coalesce(p_sort_order, 0)),
    null, null);

  perform public.rebuild_public_status_snapshot();

  return jsonb_build_object('id', v_id);
end;
$$;

revoke all on function public.save_ops_service_component(
  uuid, text, text, text, integer, boolean) from public, anon;
grant execute on function public.save_ops_service_component(
  uuid, text, text, text, integer, boolean) to authenticated;
grant execute on function public.save_ops_service_component(
  uuid, text, text, text, integer, boolean) to service_role;

-- Ops から Snapshot を手動再生成する。
create or replace function public.rebuild_ops_status_snapshot()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_result jsonb;
begin
  perform public.incident_require('incident.write');
  v_result := public.rebuild_public_status_snapshot();

  perform public.log_admin_audit(
    'incident.snapshot_rebuilt', 'success', 'public_status_snapshots',
    (v_result ->> 'snapshotVersion'), null, null, v_result, null, null);

  return v_result;
end;
$$;

revoke all on function public.rebuild_ops_status_snapshot()
  from public, anon;
grant execute on function public.rebuild_ops_status_snapshot()
  to authenticated;
grant execute on function public.rebuild_ops_status_snapshot()
  to service_role;

-- ------------------------------------------------------------
-- 12. Scheduled Worker 用 RPC
--
-- 予定開始時刻を過ぎた scheduled を investigating へ進める。
-- **自動で resolved にはしない**（終了予定超過は Ops へ表示するだけ）。
-- ------------------------------------------------------------
create or replace function public.process_scheduled_incidents()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_started integer := 0;
  v_overdue integer := 0;
  v_row record;
begin
  for v_row in
    select * from public.service_incidents
    where status = 'scheduled'
      and scheduled_start_at is not null
      and scheduled_start_at <= now()
    for update skip locked
  loop
    update public.service_incidents
    set status = 'investigating',
        current_version = current_version + 1
    where id = v_row.id;

    insert into public.incident_events (
      incident_id, event_type, before_value, after_value
    ) values (v_row.id, 'status_changed',
              jsonb_build_object('status', 'scheduled'),
              jsonb_build_object('status', 'investigating'));
    v_started := v_started + 1;
  end loop;

  -- 終了予定を過ぎたものは「超過」として記録するだけ（自動解決しない）。
  for v_row in
    select si.* from public.service_incidents si
    where si.status in ('investigating', 'identified', 'monitoring')
      and si.incident_type = 'maintenance'
      and si.scheduled_end_at is not null
      and si.scheduled_end_at < now()
      and not exists (
        select 1 from public.incident_events e
        where e.incident_id = si.id and e.event_type = 'schedule_overdue'
      )
  loop
    insert into public.incident_events (
      incident_id, event_type, after_value
    ) values (v_row.id, 'schedule_overdue',
              jsonb_build_object('scheduledEndAt',
                to_char(v_row.scheduled_end_at at time zone 'utc',
                        'YYYY-MM-DD"T"HH24:MI:SS"Z"')));
    v_overdue := v_overdue + 1;
  end loop;

  if v_started > 0 then
    perform public.rebuild_public_status_snapshot();
  end if;

  return jsonb_build_object('started', v_started, 'overdue', v_overdue);
end;
$$;

revoke all on function public.process_scheduled_incidents()
  from public, anon, authenticated;
grant execute on function public.process_scheduled_incidents() to service_role;

-- ------------------------------------------------------------
-- 13. Phase OPS-4 §1: OPS-3.1 表示補正用の集計 RPC
--
-- Outbox の `sent` は「notification_jobs を作れた」まで。
-- Push Job 側の状態を **別物として** Ops へ返す。
-- 通知処理・冪等・Retry は変更しない（参照のみ）。
-- ------------------------------------------------------------
create or replace function public.get_ops_ticket_push_job_state(
  p_ticket_id uuid
) returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_ticket public.support_tickets%rowtype;
begin
  perform public.ticket_require('ticket.read');
  v_ticket := public.ticket_assert_scope(p_ticket_id);

  return (
    select jsonb_build_object(
      'ticketId', v_ticket.id,
      'queued', count(*) filter (where j.status = 'queued')::integer,
      'sending', count(*) filter (where j.status = 'sending')::integer,
      'sent', count(*) filter (where j.status = 'sent')::integer,
      'skipped', count(*) filter (where j.status = 'skipped')::integer,
      'failed', count(*) filter (where j.status = 'failed')::integer,
      'retry', count(*) filter (where j.status = 'retry')::integer,
      'cancelled', count(*) filter (where j.status = 'cancelled')::integer,
      'latestStatus', (
        select j2.status from public.notification_jobs j2
        where j2.notification_type = 'support_reply'
          and j2.dedupe_key in (
            select o.dedupe_key
            from public.support_ticket_notification_outbox o
            where o.ticket_id = v_ticket.id)
        order by j2.created_at desc limit 1),
      'latestErrorCode', (
        select j2.error_code from public.notification_jobs j2
        where j2.notification_type = 'support_reply'
          and j2.dedupe_key in (
            select o.dedupe_key
            from public.support_ticket_notification_outbox o
            where o.ticket_id = v_ticket.id)
        order by j2.created_at desc limit 1)
    )
    from public.notification_jobs j
    where j.notification_type = 'support_reply'
      and j.dedupe_key in (
        select o.dedupe_key
        from public.support_ticket_notification_outbox o
        where o.ticket_id = v_ticket.id)
  );
end;
$$;

revoke all on function public.get_ops_ticket_push_job_state(uuid)
  from public, anon;
grant execute on function public.get_ops_ticket_push_job_state(uuid)
  to authenticated;
grant execute on function public.get_ops_ticket_push_job_state(uuid)
  to service_role;

-- 初回 Snapshot（対象が無くても「正常」の Snapshot を 1 件作る）。
select public.rebuild_public_status_snapshot()
where not exists (select 1 from public.public_status_snapshots);
