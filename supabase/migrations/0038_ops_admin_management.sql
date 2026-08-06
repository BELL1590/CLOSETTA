-- =============================================================
-- CLOSETTA Phase OPS-8 : 管理者アカウント・招待・Role変更・緊急無効化・
--                        MFA復旧・アクセスレビュー
--
-- 監査で確認した最新番号 0037 の次として 0038 を採番した。
-- **既存 migration は書き換えない**。
--
-- 既存を作り直さない:
--   admin_users / admin_permissions / admin_role_permissions /
--   has_admin_permission() / get_current_admin_context() /
--   current_admin_aal() / admin_audit_logs / 固定 Role 5 種
--
-- 方針:
--   1. **Browser から Auth Admin API を呼ばない。**
--      招待 / Auth Ban / MFA Factor 削除は service_role を持つ
--      Edge Function だけが行う
--   2. **service_role / Full Email / Invite Token / JWT / MFA Secret /
--      Factor ID を DB へ保存しない**（列そのものを作らない）
--   3. **管理者権限の剥奪で Auth User を削除しない。**
--      管理者無効化 ≠ CLOSETTA アカウント削除
--   4. 緊急無効化は **先に `admin_users.is_active = false` を確定**し、
--      その後に Auth Ban を実行する。
--      **Auth Ban が失敗しても Active へ戻さない**
--   5. **最後の Active Owner を無効化・降格できない**
--   6. Owner 昇格 / Owner 降格 / 再有効化 / MFA 復旧は
--      **別管理者による二者承認**。自己承認を禁止する
--   7. **MFA Factor を auth.mfa_factors から直接 DELETE しない。**
--      サーバー専用の Auth Admin API を使う
--   8. **Permission Matrix は読み取り専用。**
--      Browser から Role Permission を編集する機能を作らない
--
-- 冪等に書く。
-- =============================================================

-- ------------------------------------------------------------
-- 1. Permission 追加（0028 のカタログへ足す）
--
-- 既存 admin.manage は owner だけを維持する。
-- ------------------------------------------------------------
insert into public.admin_permissions (permission_key, description) values
  ('admin.read',          '管理者一覧・アクセスレビューの閲覧（OPS-8）'),
  ('admin.access_review', 'アクセスレビューの作成・提出・承認（OPS-8）')
on conflict (permission_key) do update
  set description = excluded.description;

-- Role への割当（指示書 §5）。
--   owner            : admin.read / admin.manage / admin.access_review
--   operations_admin : admin.read のみ（変更操作は持たない）
insert into public.admin_role_permissions (role, permission_key) values
  ('owner', 'admin.read'),
  ('owner', 'admin.access_review'),
  ('operations_admin', 'admin.read')
on conflict (role, permission_key) do nothing;

-- ------------------------------------------------------------
-- 2. admin_users の拡張
--
-- **保存しない**: IP / User Agent 全文 / Device Fingerprint /
-- MFA Secret / Email / JWT / Session Token。列そのものを作らない。
-- ------------------------------------------------------------
alter table public.admin_users
  add column if not exists access_version integer not null default 1;
alter table public.admin_users
  add column if not exists role_changed_at timestamptz;
alter table public.admin_users
  add column if not exists role_changed_by uuid references auth.users(id)
    on delete set null;
alter table public.admin_users
  add column if not exists disabled_at timestamptz;
alter table public.admin_users
  add column if not exists disabled_by uuid references auth.users(id)
    on delete set null;
alter table public.admin_users
  add column if not exists disabled_reason_code text;
alter table public.admin_users
  add column if not exists reactivated_at timestamptz;
alter table public.admin_users
  add column if not exists reactivated_by uuid references auth.users(id)
    on delete set null;
-- 「最後に Ops を開いた時刻」。**オンライン中とは断定しない。**
alter table public.admin_users
  add column if not exists last_ops_seen_at timestamptz;
alter table public.admin_users
  add column if not exists last_aal2_seen_at timestamptz;
alter table public.admin_users
  add column if not exists last_route_category text;
alter table public.admin_users
  add column if not exists last_access_reviewed_at timestamptz;
alter table public.admin_users
  add column if not exists invitation_id uuid;
-- Auth Ban の結果。**Ban 内部情報や Provider 応答全文は入れない。**
alter table public.admin_users
  add column if not exists auth_ban_state text not null default 'none';
alter table public.admin_users
  add column if not exists auth_ban_attempted_at timestamptz;
-- MFA が確認済みかどうか（**Factor ID / Secret は保存しない**）。
alter table public.admin_users
  add column if not exists mfa_verified boolean not null default false;
alter table public.admin_users
  add column if not exists mfa_verified_at timestamptz;

alter table public.admin_users
  drop constraint if exists admin_users_disabled_reason_check;
alter table public.admin_users
  add constraint admin_users_disabled_reason_check
  check (disabled_reason_code is null
         or disabled_reason_code in ('employment_ended', 'role_changed',
                                     'security_incident', 'account_compromise',
                                     'mfa_lost', 'inactive_account',
                                     'access_review', 'manual_emergency'));

alter table public.admin_users
  drop constraint if exists admin_users_auth_ban_state_check;
alter table public.admin_users
  add constraint admin_users_auth_ban_state_check
  check (auth_ban_state in ('none', 'banned', 'ban_failed', 'unban_failed'));

-- 画面で「最後に見た場所」を出すための粗いカテゴリだけ。
-- **Full URL / Query / Ticket ID / Customer ID は入れない。**
alter table public.admin_users
  drop constraint if exists admin_users_last_route_category_check;
alter table public.admin_users
  add constraint admin_users_last_route_category_check
  check (last_route_category is null
         or last_route_category in ('dashboard', 'audit', 'system', 'faq',
                                    'tickets', 'notifications', 'incidents',
                                    'billing', 'ai', 'releases', 'settings'));

create index if not exists admin_users_role_idx
  on public.admin_users(role, is_active);

-- ------------------------------------------------------------
-- 3. admin_invitations
--
-- **Full Email / Invite Token / 招待 URL を保存しない。**
-- 保持するのは SHA-256 の Email Hash と Masked Email だけ。
-- ------------------------------------------------------------
create table if not exists public.admin_invitations (
  id uuid primary key default gen_random_uuid(),
  public_id text unique not null,
  -- SHA-256 hex（Edge Function 側でハッシュしてから渡す）。
  email_hash text not null,
  -- 表示用のマスク（例: `a***@e***.com`）。
  email_masked text not null,
  requested_role text not null,
  display_name text,
  status text not null default 'draft',
  -- Auth User ID はサーバー側で解決した値のみ入る。
  auth_user_id uuid references auth.users(id) on delete set null,
  send_count integer not null default 0,
  last_sent_at timestamptz,
  expires_at timestamptz,
  accepted_at timestamptz,
  cancelled_at timestamptz,
  failed_at timestamptz,
  failure_code text,
  created_by uuid not null references auth.users(id) on delete cascade,
  current_version integer not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  constraint admin_invitations_public_id_format
    check (public_id ~ '^ADM-INV-[0-9]{8}-[0-9A-Z]{6}$'),
  constraint admin_invitations_email_hash_format
    check (email_hash ~ '^[0-9a-f]{64}$'),
  -- **Masked Email に完全なメールを入れさせない**（必ず `*` を含む）。
  constraint admin_invitations_email_masked_format
    check (email_masked ~ '\*' and length(email_masked) between 3 and 64),
  -- **owner を直接招待できない。** 通常 Role で招待し、別承認で昇格する。
  constraint admin_invitations_role_check
    check (requested_role in ('operations_admin', 'support', 'billing',
                              'readonly')),
  constraint admin_invitations_status_check
    check (status in ('draft', 'sending', 'invited', 'accepted', 'expired',
                      'cancelled', 'failed')),
  constraint admin_invitations_display_name_check
    check (display_name is null
           or (length(display_name) between 1 and 40 and display_name !~ '@')),
  constraint admin_invitations_send_count_range
    check (send_count between 0 and 5),
  constraint admin_invitations_failure_code_format
    check (failure_code is null or failure_code ~ '^[a-z][a-z0-9_]{0,39}$')
);

-- 同一 Email Hash の未完了招待は 1 件だけ。
create unique index if not exists admin_invitations_open_unique
  on public.admin_invitations(email_hash)
  where status in ('draft', 'sending', 'invited');

create index if not exists admin_invitations_status_idx
  on public.admin_invitations(status, created_at desc);

drop trigger if exists set_admin_invitations_updated_at
  on public.admin_invitations;
create trigger set_admin_invitations_updated_at
  before update on public.admin_invitations
  for each row execute function public.set_updated_at();

alter table public.admin_users
  drop constraint if exists admin_users_invitation_fk;
alter table public.admin_users
  add constraint admin_users_invitation_fk
  foreign key (invitation_id) references public.admin_invitations(id)
  on delete set null;

-- ------------------------------------------------------------
-- 4. admin_change_requests（二者承認）
--
-- **requested_by <> reviewed_by を DB で強制する。**
-- ------------------------------------------------------------
create table if not exists public.admin_change_requests (
  id uuid primary key default gen_random_uuid(),
  public_id text unique not null,
  target_admin_user_id uuid not null
    references public.admin_users(user_id) on delete cascade,
  change_type text not null,
  before_snapshot jsonb,
  after_snapshot jsonb,
  reason_code text not null,
  reason_note text,
  status text not null default 'pending',
  requested_by uuid not null references auth.users(id) on delete cascade,
  reviewed_by uuid references auth.users(id) on delete set null,
  requested_at timestamptz not null default now(),
  reviewed_at timestamptz,
  expires_at timestamptz not null default (now() + interval '7 days'),
  executed_at timestamptz,
  failure_code text,
  current_version integer not null default 1,

  constraint admin_change_requests_public_id_format
    check (public_id ~ '^ADM-CHG-[0-9]{8}-[0-9A-Z]{6}$'),
  constraint admin_change_requests_type_check
    check (change_type in ('promote_to_owner', 'demote_owner',
                           'reactivate_admin', 'mfa_factor_reset',
                           'rollout_owner_recovery')),
  constraint admin_change_requests_status_check
    check (status in ('pending', 'approved', 'rejected', 'expired',
                      'cancelled', 'executed', 'failed')),
  constraint admin_change_requests_reason_check
    check (reason_code in ('employment_ended', 'role_changed',
                           'security_incident', 'account_compromise',
                           'mfa_lost', 'inactive_account', 'access_review',
                           'manual_emergency')),
  constraint admin_change_requests_note_len
    check (reason_note is null or length(reason_note) <= 300),
  -- **自己承認の禁止。**
  constraint admin_change_requests_no_self_approval
    check (reviewed_by is null or reviewed_by <> requested_by),
  -- **対象本人は申請できない。**
  constraint admin_change_requests_no_self_request
    check (target_admin_user_id <> requested_by),
  constraint admin_change_requests_failure_code_format
    check (failure_code is null or failure_code ~ '^[a-z][a-z0-9_]{0,39}$')
);

create index if not exists admin_change_requests_target_idx
  on public.admin_change_requests(target_admin_user_id, requested_at desc);
create index if not exists admin_change_requests_status_idx
  on public.admin_change_requests(status, requested_at desc);

-- 同じ対象・同じ種別の pending は 1 件だけ。
create unique index if not exists admin_change_requests_pending_unique
  on public.admin_change_requests(target_admin_user_id, change_type)
  where status = 'pending';

-- ------------------------------------------------------------
-- 5. admin_security_events
--
-- **保存しない**: Full Email / Factor ID 平文 / Token / JWT /
-- Provider Response 全文 / IP / User Agent。
-- Factor ID が必要なときは Hash だけを safe_metadata に入れる。
-- ------------------------------------------------------------
create table if not exists public.admin_security_events (
  id uuid primary key default gen_random_uuid(),
  target_admin_user_id uuid
    references public.admin_users(user_id) on delete set null,
  event_type text not null,
  result_status text not null,
  reason_code text,
  safe_metadata jsonb,
  actor_user_id uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),

  constraint admin_security_events_type_check
    check (event_type in ('invite_sent', 'invite_resent', 'invite_cancelled',
                          'invite_failed', 'role_changed', 'owner_promoted',
                          'owner_demoted', 'admin_disabled',
                          'admin_reactivated', 'auth_ban_succeeded',
                          'auth_ban_failed', 'auth_unban_succeeded',
                          'auth_unban_failed', 'mfa_reset_requested',
                          'mfa_factor_deleted', 'mfa_reset_failed',
                          'access_review_completed')),
  constraint admin_security_events_result_check
    check (result_status in ('success', 'failure', 'skipped')),
  constraint admin_security_events_reason_format
    check (reason_code is null or reason_code ~ '^[a-z][a-z0-9_]{0,39}$'),
  -- safe_metadata が大きくなりすぎないようにする（本文を入れない歯止め）。
  constraint admin_security_events_metadata_size
    check (safe_metadata is null or pg_column_size(safe_metadata) <= 2048)
);

create index if not exists admin_security_events_target_idx
  on public.admin_security_events(target_admin_user_id, created_at desc);
create index if not exists admin_security_events_type_idx
  on public.admin_security_events(event_type, created_at desc);

-- ------------------------------------------------------------
-- 6. admin_access_reviews / items
-- ------------------------------------------------------------
create table if not exists public.admin_access_reviews (
  id uuid primary key default gen_random_uuid(),
  public_id text unique not null,
  review_period text not null,
  status text not null default 'draft',
  due_at timestamptz not null,
  created_by uuid not null references auth.users(id) on delete cascade,
  submitted_by uuid references auth.users(id) on delete set null,
  approved_by uuid references auth.users(id) on delete set null,
  submitted_at timestamptz,
  approved_at timestamptz,
  current_version integer not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  constraint admin_access_reviews_public_id_format
    check (public_id ~ '^ADM-REV-[0-9]{8}-[0-9A-Z]{6}$'),
  -- 例: 2026-Q3
  constraint admin_access_reviews_period_format
    check (review_period ~ '^[0-9]{4}-Q[1-4]$'),
  constraint admin_access_reviews_status_check
    check (status in ('draft', 'in_progress', 'pending_approval', 'completed',
                      'cancelled', 'overdue')),
  -- **作成者は最終承認できない。**
  constraint admin_access_reviews_no_self_approval
    check (approved_by is null or approved_by <> created_by)
);

create unique index if not exists admin_access_reviews_period_unique
  on public.admin_access_reviews(review_period)
  where status <> 'cancelled';

drop trigger if exists set_admin_access_reviews_updated_at
  on public.admin_access_reviews;
create trigger set_admin_access_reviews_updated_at
  before update on public.admin_access_reviews
  for each row execute function public.set_updated_at();

create table if not exists public.admin_access_review_items (
  id uuid primary key default gen_random_uuid(),
  review_id uuid not null
    references public.admin_access_reviews(id) on delete cascade,
  admin_user_id uuid not null
    references public.admin_users(user_id) on delete cascade,
  role_snapshot text not null,
  active_snapshot boolean not null,
  last_seen_snapshot timestamptz,
  decision text,
  proposed_role text,
  reason_code text,
  note text,
  reviewed_by uuid references auth.users(id) on delete set null,
  reviewed_at timestamptz,

  unique (review_id, admin_user_id),
  constraint admin_access_review_items_decision_check
    check (decision is null
           or decision in ('retain', 'change_role', 'disable',
                           'needs_followup')),
  constraint admin_access_review_items_proposed_role_check
    check (proposed_role is null
           or proposed_role in ('owner', 'operations_admin', 'support',
                                'billing', 'readonly')),
  constraint admin_access_review_items_reason_check
    check (reason_code is null
           or reason_code in ('employment_ended', 'role_changed',
                              'security_incident', 'account_compromise',
                              'mfa_lost', 'inactive_account', 'access_review',
                              'manual_emergency')),
  constraint admin_access_review_items_note_len
    check (note is null or length(note) <= 300),
  -- change_role を選んだら提案 Role が必要。
  constraint admin_access_review_items_change_needs_role
    check (decision <> 'change_role' or proposed_role is not null)
);

create index if not exists admin_access_review_items_review_idx
  on public.admin_access_review_items(review_id);

-- ------------------------------------------------------------
-- 7. RLS
--
-- SELECT だけポリシーを作る。INSERT / UPDATE / DELETE は作らない。
-- **admin_users には今回もブラウザ用の書き込みポリシーを作らない。**
-- ------------------------------------------------------------
alter table public.admin_invitations enable row level security;
alter table public.admin_change_requests enable row level security;
alter table public.admin_security_events enable row level security;
alter table public.admin_access_reviews enable row level security;
alter table public.admin_access_review_items enable row level security;

drop policy if exists "admin_invitations_select_ops" on public.admin_invitations;
create policy "admin_invitations_select_ops" on public.admin_invitations
  for select using (public.has_admin_permission('admin.manage'));

drop policy if exists "admin_change_requests_select_ops"
  on public.admin_change_requests;
create policy "admin_change_requests_select_ops"
  on public.admin_change_requests
  for select using (public.has_admin_permission('admin.manage'));

-- Security Event の詳細は operations_admin へ見せない（admin.manage のみ）。
drop policy if exists "admin_security_events_select_ops"
  on public.admin_security_events;
create policy "admin_security_events_select_ops"
  on public.admin_security_events
  for select using (public.has_admin_permission('admin.manage'));

drop policy if exists "admin_access_reviews_select_ops"
  on public.admin_access_reviews;
create policy "admin_access_reviews_select_ops" on public.admin_access_reviews
  for select using (public.has_admin_permission('admin.read'));

drop policy if exists "admin_access_review_items_select_ops"
  on public.admin_access_review_items;
create policy "admin_access_review_items_select_ops"
  on public.admin_access_review_items
  for select using (public.has_admin_permission('admin.read'));

revoke all on table public.admin_invitations from public, anon, authenticated;
revoke all on table public.admin_change_requests
  from public, anon, authenticated;
revoke all on table public.admin_security_events
  from public, anon, authenticated;
revoke all on table public.admin_access_reviews
  from public, anon, authenticated;
revoke all on table public.admin_access_review_items
  from public, anon, authenticated;

grant select on table public.admin_invitations to authenticated;
grant select on table public.admin_change_requests to authenticated;
grant select on table public.admin_security_events to authenticated;
grant select on table public.admin_access_reviews to authenticated;
grant select on table public.admin_access_review_items to authenticated;

grant select, insert, update on table public.admin_invitations to service_role;
grant select, insert, update on table public.admin_change_requests
  to service_role;
grant select, insert on table public.admin_security_events to service_role;
grant select, insert, update on table public.admin_access_reviews
  to service_role;
grant select, insert, update on table public.admin_access_review_items
  to service_role;

-- ------------------------------------------------------------
-- 8. 共通ヘルパー
-- ------------------------------------------------------------
create or replace function public.admin_require(p_permission_key text)
returns void
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.has_admin_permission(p_permission_key) then
    raise exception 'OPS_ADMIN_FORBIDDEN' using errcode = '42501';
  end if;
end;
$$;

revoke all on function public.admin_require(text) from public, anon;
grant execute on function public.admin_require(text) to authenticated;
grant execute on function public.admin_require(text) to service_role;

create or replace function public.generate_admin_public_id(p_prefix text)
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
  if p_prefix not in ('ADM-INV', 'ADM-CHG', 'ADM-REV') then
    raise exception 'OPS_ADMIN_UNEXPECTED' using errcode = '22023';
  end if;
  for attempt in 1..10 loop
    v_suffix := '';
    for i in 1..6 loop
      v_suffix := v_suffix ||
        substr(v_alphabet, 1 + floor(random() * length(v_alphabet))::int, 1);
    end loop;
    v_candidate := p_prefix || '-'
                   || to_char(now() at time zone 'utc', 'YYYYMMDD')
                   || '-' || v_suffix;
    if p_prefix = 'ADM-INV' then
      if not exists (select 1 from public.admin_invitations
                     where public_id = v_candidate) then
        return v_candidate;
      end if;
    elsif p_prefix = 'ADM-CHG' then
      if not exists (select 1 from public.admin_change_requests
                     where public_id = v_candidate) then
        return v_candidate;
      end if;
    else
      if not exists (select 1 from public.admin_access_reviews
                     where public_id = v_candidate) then
        return v_candidate;
      end if;
    end if;
  end loop;
  raise exception 'OPS_ADMIN_UNEXPECTED' using errcode = 'P0001';
end;
$$;

revoke all on function public.generate_admin_public_id(text)
  from public, anon, authenticated;
grant execute on function public.generate_admin_public_id(text) to service_role;

-- 現在の Active Owner の数。**最終 Owner 保護**に使う。
create or replace function public.count_active_owners()
returns integer
language sql
stable
security definer
set search_path = public
as $$
  select count(*)::integer from public.admin_users
  where role = 'owner' and is_active;
$$;

revoke all on function public.count_active_owners() from public, anon;
grant execute on function public.count_active_owners() to authenticated;
grant execute on function public.count_active_owners() to service_role;

-- 対象を取得して Optimistic Lock を検証する。
create or replace function public.admin_fetch_locked(
  p_admin_user_id uuid,
  p_expected_version integer
) returns public.admin_users
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.admin_users%rowtype;
begin
  select * into v_row from public.admin_users
  where user_id = p_admin_user_id for update;
  if not found then
    raise exception 'OPS_ADMIN_NOT_FOUND' using errcode = 'P0002';
  end if;
  if p_expected_version is null
     or v_row.access_version is distinct from p_expected_version then
    raise exception 'OPS_ADMIN_VERSION_CONFLICT' using errcode = '40001';
  end if;
  return v_row;
end;
$$;

revoke all on function public.admin_fetch_locked(uuid, integer)
  from public, anon, authenticated;
grant execute on function public.admin_fetch_locked(uuid, integer)
  to service_role;

-- Security Event の記録（**Token / Factor ID / Full Email を渡さない**）。
create or replace function public.record_admin_security_event(
  p_target_admin_user_id uuid,
  p_event_type text,
  p_result_status text,
  p_reason_code text,
  p_safe_metadata jsonb
) returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_key text;
begin
  -- 機微なキーが混ざっていないか SQL 側でも歯止めをかける。
  if p_safe_metadata is not null then
    for v_key in select jsonb_object_keys(p_safe_metadata) loop
      if lower(v_key) in ('email', 'token', 'jwt', 'secret', 'factorid',
                          'factor_id', 'password', 'accesstoken',
                          'refreshtoken', 'ip', 'useragent', 'user_agent') then
        raise exception 'OPS_ADMIN_UNEXPECTED' using errcode = '22023';
      end if;
    end loop;
  end if;

  insert into public.admin_security_events (
    target_admin_user_id, event_type, result_status, reason_code,
    safe_metadata, actor_user_id
  ) values (
    p_target_admin_user_id, p_event_type, p_result_status, p_reason_code,
    p_safe_metadata, auth.uid()
  );
end;
$$;

revoke all on function public.record_admin_security_event(
  uuid, text, text, text, jsonb) from public, anon, authenticated;
grant execute on function public.record_admin_security_event(
  uuid, text, text, text, jsonb) to service_role;

-- ------------------------------------------------------------
-- 9. 管理者 Activity（安全な Heartbeat）
--
-- **保存しない**: Full URL / Query / IP / User Agent /
-- Browser Fingerprint / Ticket ID / Customer ID / User ID。
-- 「オンライン中」とは断定しない（最後に見た時刻だけ）。
-- ------------------------------------------------------------
create or replace function public.record_ops_admin_activity(
  p_route_category text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_aal text := coalesce(nullif(auth.jwt() ->> 'aal', ''), 'unknown');
  v_row public.admin_users%rowtype;
begin
  if auth.uid() is null then
    raise exception 'OPS_ADMIN_FORBIDDEN' using errcode = '42501';
  end if;

  select * into v_row from public.admin_users where user_id = auth.uid();
  if not found or not v_row.is_active then
    raise exception 'OPS_ADMIN_FORBIDDEN' using errcode = '42501';
  end if;

  -- 5 分に 1 回以下に抑える（呼びすぎても書き込まない）。
  if v_row.last_ops_seen_at is not null
     and v_row.last_ops_seen_at > now() - interval '5 minutes' then
    return jsonb_build_object('recorded', false);
  end if;

  update public.admin_users
  set last_ops_seen_at = now(),
      last_aal2_seen_at = case when v_aal = 'aal2' then now()
                               else last_aal2_seen_at end,
      last_route_category = case
        when p_route_category in ('dashboard', 'audit', 'system', 'faq',
                                  'tickets', 'notifications', 'incidents',
                                  'billing', 'ai', 'releases', 'settings')
        then p_route_category else last_route_category end,
      -- MFA を通したことがある事実だけ残す（Factor ID / Secret は持たない）。
      mfa_verified = case when v_aal = 'aal2' then true else mfa_verified end,
      mfa_verified_at = case when v_aal = 'aal2' and not mfa_verified
                             then now() else mfa_verified_at end
  where user_id = auth.uid();

  return jsonb_build_object('recorded', true);
end;
$$;

revoke all on function public.record_ops_admin_activity(text)
  from public, anon;
grant execute on function public.record_ops_admin_activity(text)
  to authenticated;
grant execute on function public.record_ops_admin_activity(text)
  to service_role;

-- ------------------------------------------------------------
-- 10. Ops 参照 RPC
--
-- **Full Email / Auth User ID 全文 / Factor ID / Ban 内部情報 /
-- JWT / IP / User Agent を返さない。**
-- operations_admin（admin.read のみ）には操作系の情報を出さない。
-- ------------------------------------------------------------
create or replace function public.get_ops_admin_overview()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case when public.has_admin_permission('admin.read') then
    jsonb_build_object(
      'activeAdminCount', (select count(*)::integer from public.admin_users
                           where is_active),
      'disabledAdminCount', (select count(*)::integer from public.admin_users
                             where not is_active),
      'activeOwnerCount', public.count_active_owners(),
      'roleCounts', coalesce((
        select jsonb_object_agg(t.role, t.count)
        from (
          select role, count(*)::integer as count
          from public.admin_users where is_active group by role
        ) t
      ), '{}'::jsonb),
      'mfaUnverifiedCount', (select count(*)::integer from public.admin_users
                             where is_active and not mfa_verified),
      'staleAdminCount', (
        select count(*)::integer from public.admin_users
        where is_active
          and (last_ops_seen_at is null
               or last_ops_seen_at < now() - interval '90 days')),
      -- 招待・承認待ち・Ban 失敗は admin.manage のときだけ数える。
      'pendingInvitationCount', case
        when public.has_admin_permission('admin.manage') then
          (select count(*)::integer from public.admin_invitations
           where status in ('draft', 'sending', 'invited'))
        else null end,
      'authBanFailedCount', case
        when public.has_admin_permission('admin.manage') then
          (select count(*)::integer from public.admin_users
           where auth_ban_state in ('ban_failed', 'unban_failed'))
        else null end,
      'pendingChangeRequestCount', case
        when public.has_admin_permission('admin.manage') then
          (select count(*)::integer from public.admin_change_requests
           where status = 'pending' and expires_at > now())
        else null end,
      'openAccessReview', (
        select jsonb_build_object(
          'publicId', r.public_id,
          'reviewPeriod', r.review_period,
          'status', r.status,
          'dueAt', to_char(r.due_at at time zone 'utc',
                           'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
          'isOverdue', r.due_at < now() and r.status <> 'completed')
        from public.admin_access_reviews r
        where r.status in ('draft', 'in_progress', 'pending_approval',
                           'overdue')
        order by r.due_at limit 1),
      'generatedAt', to_char(now() at time zone 'utc',
                             'YYYY-MM-DD"T"HH24:MI:SS"Z"')
    )
  else null end;
$$;

revoke all on function public.get_ops_admin_overview() from public, anon;
grant execute on function public.get_ops_admin_overview() to authenticated;
grant execute on function public.get_ops_admin_overview() to service_role;

create or replace function public.get_ops_admins()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case when public.has_admin_permission('admin.read') then
    coalesce(jsonb_agg(row_to_json(t) order by t.role, t."displayName"),
             '[]'::jsonb)
  else null end
  from (
    select a.user_id as "adminUserId",
           a.display_name as "displayName",
           a.role,
           a.is_active as "isActive",
           a.mfa_verified as "mfaVerified",
           a.access_version as "version",
           -- Masked Email は招待経由の分だけ（Full Email は保持していない）。
           (select i.email_masked from public.admin_invitations i
            where i.id = a.invitation_id) as "maskedEmail",
           to_char(a.last_ops_seen_at at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "lastOpsSeenAt",
           to_char(a.last_aal2_seen_at at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "lastAal2SeenAt",
           to_char(a.last_access_reviewed_at at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "lastReviewedAt",
           a.last_route_category as "lastRouteCategory",
           a.disabled_reason_code as "disabledReasonCode",
           -- Ban 内部情報は admin.manage のときだけ。
           case when public.has_admin_permission('admin.manage')
                then a.auth_ban_state else null end as "authBanState",
           case when public.has_admin_permission('admin.manage') then (
             select count(*)::integer from public.admin_change_requests c
             where c.target_admin_user_id = a.user_id
               and c.status = 'pending' and c.expires_at > now())
                else null end as "pendingChangeCount",
           a.user_id = auth.uid() as "isSelf"
    from public.admin_users a
  ) t;
$$;

revoke all on function public.get_ops_admins() from public, anon;
grant execute on function public.get_ops_admins() to authenticated;
grant execute on function public.get_ops_admins() to service_role;

create or replace function public.get_ops_admin(p_admin_user_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_row public.admin_users%rowtype;
  v_manage boolean := public.has_admin_permission('admin.manage');
begin
  perform public.admin_require('admin.read');

  select * into v_row from public.admin_users where user_id = p_admin_user_id;
  if not found then
    raise exception 'OPS_ADMIN_NOT_FOUND' using errcode = 'P0002';
  end if;

  return jsonb_build_object(
    'adminUserId', v_row.user_id,
    'displayName', v_row.display_name,
    'role', v_row.role,
    'isActive', v_row.is_active,
    'mfaVerified', v_row.mfa_verified,
    'version', v_row.access_version,
    'maskedEmail', (select i.email_masked from public.admin_invitations i
                    where i.id = v_row.invitation_id),
    'lastOpsSeenAt', to_char(v_row.last_ops_seen_at at time zone 'utc',
                             'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'lastAal2SeenAt', to_char(v_row.last_aal2_seen_at at time zone 'utc',
                              'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'lastReviewedAt', to_char(v_row.last_access_reviewed_at at time zone 'utc',
                              'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'lastRouteCategory', v_row.last_route_category,
    'roleChangedAt', to_char(v_row.role_changed_at at time zone 'utc',
                             'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'disabledAt', to_char(v_row.disabled_at at time zone 'utc',
                          'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'disabledReasonCode', v_row.disabled_reason_code,
    'reactivatedAt', to_char(v_row.reactivated_at at time zone 'utc',
                             'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'authBanState', case when v_manage then v_row.auth_ban_state else null end,
    'isSelf', v_row.user_id = auth.uid(),
    'isLastActiveOwner',
      v_row.role = 'owner' and v_row.is_active
      and public.count_active_owners() <= 1,
    'changeRequests', case when v_manage then coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', c.id,
        'publicId', c.public_id,
        'changeType', c.change_type,
        'status', c.status,
        'reasonCode', c.reason_code,
        'reasonNote', c.reason_note,
        'isOwnRequest', c.requested_by = auth.uid(),
        'version', c.current_version,
        'requestedAt', to_char(c.requested_at at time zone 'utc',
                               'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
        'reviewedAt', to_char(c.reviewed_at at time zone 'utc',
                              'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
        'expiresAt', to_char(c.expires_at at time zone 'utc',
                             'YYYY-MM-DD"T"HH24:MI:SS"Z"')
      ) order by c.requested_at desc)
      from public.admin_change_requests c
      where c.target_admin_user_id = p_admin_user_id
    ), '[]'::jsonb) else '[]'::jsonb end,
    'securityEvents', case when v_manage then coalesce((
      select jsonb_agg(jsonb_build_object(
        'eventType', e.event_type,
        'resultStatus', e.result_status,
        'reasonCode', e.reason_code,
        'safeMetadata', e.safe_metadata,
        'createdAt', to_char(e.created_at at time zone 'utc',
                             'YYYY-MM-DD"T"HH24:MI:SS"Z"')
      ) order by e.created_at desc)
      from (
        select * from public.admin_security_events
        where target_admin_user_id = p_admin_user_id
        order by created_at desc limit 20
      ) e
    ), '[]'::jsonb) else '[]'::jsonb end
  );
end;
$$;

revoke all on function public.get_ops_admin(uuid) from public, anon;
grant execute on function public.get_ops_admin(uuid) to authenticated;
grant execute on function public.get_ops_admin(uuid) to service_role;

create or replace function public.get_ops_admin_invitations(p_status text)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case when public.has_admin_permission('admin.manage') then
    coalesce(jsonb_agg(row_to_json(t) order by t."createdAt" desc), '[]'::jsonb)
  else null end
  from (
    select i.id,
           i.public_id as "publicId",
           -- **Full Email は保持していない。Masked のみ。**
           i.email_masked as "maskedEmail",
           i.requested_role as "requestedRole",
           i.display_name as "displayName",
           i.status,
           i.send_count as "sendCount",
           i.current_version as "version",
           i.failure_code as "failureCode",
           to_char(i.last_sent_at at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "lastSentAt",
           to_char(i.expires_at at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "expiresAt",
           to_char(i.created_at at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "createdAt",
           -- 再送可能になるまでの目安（15 分間隔）。
           (i.last_sent_at is null
            or i.last_sent_at < now() - interval '15 minutes')
             as "canResendNow"
    from public.admin_invitations i
    where (p_status is null or i.status = p_status)
    order by i.created_at desc
    limit 200
  ) t;
$$;

revoke all on function public.get_ops_admin_invitations(text)
  from public, anon;
grant execute on function public.get_ops_admin_invitations(text)
  to authenticated;
grant execute on function public.get_ops_admin_invitations(text)
  to service_role;

-- **Permission Matrix は読み取り専用。**
-- Browser から Role Permission を編集する RPC は作らない。
create or replace function public.get_ops_permission_matrix()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case when public.has_admin_permission('admin.read') then
    jsonb_build_object(
      'permissions', coalesce((
        select jsonb_agg(jsonb_build_object(
          'permissionKey', p.permission_key,
          'description', p.description) order by p.permission_key)
        from public.admin_permissions p
      ), '[]'::jsonb),
      'roles', coalesce((
        select jsonb_object_agg(t.role, t.keys)
        from (
          select rp.role,
                 jsonb_agg(rp.permission_key order by rp.permission_key) as keys
          from public.admin_role_permissions rp
          group by rp.role
        ) t
      ), '{}'::jsonb),
      'readOnly', true
    )
  else null end;
$$;

revoke all on function public.get_ops_permission_matrix() from public, anon;
grant execute on function public.get_ops_permission_matrix() to authenticated;
grant execute on function public.get_ops_permission_matrix() to service_role;

create or replace function public.get_ops_admin_security_events(p_limit integer)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  -- **Security Event の詳細は admin.manage のみ。**
  select case when public.has_admin_permission('admin.manage') then
    coalesce(jsonb_agg(row_to_json(t) order by t."createdAt" desc), '[]'::jsonb)
  else null end
  from (
    select e.event_type as "eventType",
           e.result_status as "resultStatus",
           e.reason_code as "reasonCode",
           e.safe_metadata as "safeMetadata",
           (select a.display_name from public.admin_users a
            where a.user_id = e.target_admin_user_id) as "targetDisplayName",
           to_char(e.created_at at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "createdAt"
    from public.admin_security_events e
    order by e.created_at desc
    limit greatest(1, least(coalesce(p_limit, 50), 200))
  ) t;
$$;

revoke all on function public.get_ops_admin_security_events(integer)
  from public, anon;
grant execute on function public.get_ops_admin_security_events(integer)
  to authenticated;
grant execute on function public.get_ops_admin_security_events(integer)
  to service_role;

-- ------------------------------------------------------------
-- 11. 招待の DB 側 RPC（service_role 専用）
--
-- Auth Admin API の呼び出しは Edge Function が行う。
-- ここは **DB 状態だけ**を扱う。
-- ------------------------------------------------------------
create or replace function public.create_ops_admin_invitation(
  p_actor_user_id uuid,
  p_email_hash text,
  p_email_masked text,
  p_requested_role text,
  p_display_name text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
  v_public_id text;
  v_open public.admin_invitations%rowtype;
begin
  -- **owner を直接招待できない。**
  if p_requested_role not in ('operations_admin', 'support', 'billing',
                              'readonly') then
    raise exception 'OPS_ADMIN_INVALID_ROLE' using errcode = '22023';
  end if;
  if p_email_hash !~ '^[0-9a-f]{64}$' then
    raise exception 'OPS_ADMIN_UNEXPECTED' using errcode = '22023';
  end if;

  -- 同一 Email Hash の未完了招待は 1 件だけ。
  select * into v_open from public.admin_invitations
  where email_hash = p_email_hash
    and status in ('draft', 'sending', 'invited')
  limit 1;
  if found then
    raise exception 'OPS_ADMIN_INVITE_DUPLICATE' using errcode = '23505';
  end if;

  -- 既に管理者として登録済みなら重複招待を拒否する。
  if exists (
    select 1 from public.admin_users a
    join public.admin_invitations i on i.id = a.invitation_id
    where i.email_hash = p_email_hash
  ) then
    raise exception 'OPS_ADMIN_INVITE_DUPLICATE' using errcode = '23505';
  end if;

  v_public_id := public.generate_admin_public_id('ADM-INV');

  insert into public.admin_invitations (
    public_id, email_hash, email_masked, requested_role, display_name,
    status, expires_at, created_by
  ) values (
    v_public_id, p_email_hash, p_email_masked, p_requested_role,
    nullif(p_display_name, ''), 'sending', now() + interval '7 days',
    p_actor_user_id
  ) returning id into v_id;

  return jsonb_build_object('id', v_id, 'publicId', v_public_id);
end;
$$;

revoke all on function public.create_ops_admin_invitation(
  uuid, text, text, text, text) from public, anon, authenticated;
grant execute on function public.create_ops_admin_invitation(
  uuid, text, text, text, text) to service_role;

-- 招待の成功／失敗を確定し、成功時は admin_users を Upsert する。
--
-- **Auth User ID はサーバー（Edge Function）が解決した値だけを受け取る。**
-- Invite Token / Invite URL / Full Email は受け取らない。
create or replace function public.complete_ops_admin_invitation(
  p_invitation_id uuid,
  p_actor_user_id uuid,
  p_auth_user_id uuid,
  p_outcome text,
  p_failure_code text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.admin_invitations%rowtype;
begin
  select * into v_row from public.admin_invitations
  where id = p_invitation_id for update;
  if not found then
    raise exception 'OPS_ADMIN_NOT_FOUND' using errcode = 'P0002';
  end if;

  if p_outcome = 'invited' then
    if p_auth_user_id is null then
      raise exception 'OPS_ADMIN_INVITE_FAILED' using errcode = '22023';
    end if;

    -- 既に管理者なら重複登録しない（一般 User データは変更しない）。
    insert into public.admin_users (
      user_id, role, display_name, is_active, created_by, invitation_id
    ) values (
      p_auth_user_id, v_row.requested_role, v_row.display_name, true,
      p_actor_user_id, v_row.id
    )
    on conflict (user_id) do update
      set invitation_id = coalesce(public.admin_users.invitation_id,
                                   excluded.invitation_id),
          display_name = coalesce(public.admin_users.display_name,
                                  excluded.display_name);

    update public.admin_invitations
    set status = 'invited',
        auth_user_id = p_auth_user_id,
        send_count = send_count + 1,
        last_sent_at = now(),
        current_version = current_version + 1
    where id = p_invitation_id;

    perform public.record_admin_security_event(
      p_auth_user_id, 'invite_sent', 'success', null,
      jsonb_build_object('invitationPublicId', v_row.public_id,
                         'maskedEmail', v_row.email_masked,
                         'requestedRole', v_row.requested_role));

    return jsonb_build_object('status', 'invited',
                              'publicId', v_row.public_id);
  end if;

  -- 失敗: **自動で Auth User を削除しない。** 記録だけ残す。
  update public.admin_invitations
  set status = 'failed',
      failed_at = now(),
      failure_code = nullif(p_failure_code, ''),
      current_version = current_version + 1
  where id = p_invitation_id;

  perform public.record_admin_security_event(
    null, 'invite_failed', 'failure', nullif(p_failure_code, ''),
    jsonb_build_object('invitationPublicId', v_row.public_id,
                       'maskedEmail', v_row.email_masked));

  return jsonb_build_object('status', 'failed', 'publicId', v_row.public_id);
end;
$$;

revoke all on function public.complete_ops_admin_invitation(
  uuid, uuid, uuid, text, text) from public, anon, authenticated;
grant execute on function public.complete_ops_admin_invitation(
  uuid, uuid, uuid, text, text) to service_role;

-- 再送の可否判定（15 分に 1 回・最大 5 回）。
create or replace function public.claim_ops_admin_invite_resend(
  p_invitation_id uuid
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.admin_invitations%rowtype;
begin
  select * into v_row from public.admin_invitations
  where id = p_invitation_id for update;
  if not found then
    raise exception 'OPS_ADMIN_NOT_FOUND' using errcode = 'P0002';
  end if;

  -- accepted は再送しない。
  if v_row.status not in ('invited', 'failed', 'expired') then
    raise exception 'OPS_ADMIN_INVITE_FAILED' using errcode = '22023';
  end if;
  if v_row.send_count >= 5 then
    raise exception 'OPS_ADMIN_INVITE_RATE_LIMITED' using errcode = 'P0001';
  end if;
  if v_row.last_sent_at is not null
     and v_row.last_sent_at > now() - interval '15 minutes' then
    raise exception 'OPS_ADMIN_INVITE_RATE_LIMITED' using errcode = 'P0001';
  end if;

  update public.admin_invitations
  set status = 'sending', current_version = current_version + 1
  where id = p_invitation_id;

  return jsonb_build_object(
    'id', v_row.id,
    'publicId', v_row.public_id,
    'emailHash', v_row.email_hash,
    'maskedEmail', v_row.email_masked,
    'requestedRole', v_row.requested_role,
    'sendCount', v_row.send_count);
end;
$$;

revoke all on function public.claim_ops_admin_invite_resend(uuid)
  from public, anon, authenticated;
grant execute on function public.claim_ops_admin_invite_resend(uuid)
  to service_role;

-- 招待の取消。**Auth User を削除しない。**
create or replace function public.cancel_ops_admin_invitation(
  p_invitation_id uuid,
  p_actor_user_id uuid,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.admin_invitations%rowtype;
begin
  select * into v_row from public.admin_invitations
  where id = p_invitation_id for update;
  if not found then
    raise exception 'OPS_ADMIN_NOT_FOUND' using errcode = 'P0002';
  end if;
  if p_expected_version is null
     or v_row.current_version is distinct from p_expected_version then
    raise exception 'OPS_ADMIN_VERSION_CONFLICT' using errcode = '40001';
  end if;
  -- accepted は取消できない。
  if v_row.status = 'accepted' then
    raise exception 'OPS_ADMIN_INVITE_FAILED' using errcode = '22023';
  end if;

  update public.admin_invitations
  set status = 'cancelled', cancelled_at = now(),
      current_version = current_version + 1
  where id = p_invitation_id;

  -- まだ admin_users が作られていたら無効化する（削除はしない）。
  if v_row.auth_user_id is not null then
    update public.admin_users
    set is_active = false,
        disabled_at = coalesce(disabled_at, now()),
        disabled_by = p_actor_user_id,
        disabled_reason_code = coalesce(disabled_reason_code, 'role_changed'),
        access_version = access_version + 1
    where user_id = v_row.auth_user_id;
  end if;

  perform public.record_admin_security_event(
    v_row.auth_user_id, 'invite_cancelled', 'success', null,
    jsonb_build_object('invitationPublicId', v_row.public_id,
                       'maskedEmail', v_row.email_masked));

  return jsonb_build_object('status', 'cancelled',
                            'authUserId', v_row.auth_user_id);
end;
$$;

revoke all on function public.cancel_ops_admin_invitation(
  uuid, uuid, integer) from public, anon, authenticated;
grant execute on function public.cancel_ops_admin_invitation(
  uuid, uuid, integer) to service_role;

-- ------------------------------------------------------------
-- 12. Role 変更
--
-- 通常 Role 間は owner 1 名の確認で変更できる。
-- **owner 昇格 / 降格は二者承認**（admin_change_requests）。
-- ------------------------------------------------------------
create or replace function public.preview_ops_admin_role_change(
  p_admin_user_id uuid,
  p_next_role text
) returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_row public.admin_users%rowtype;
  v_issues text[] := '{}';
  v_requires_approval boolean := false;
begin
  perform public.admin_require('admin.manage');

  select * into v_row from public.admin_users where user_id = p_admin_user_id;
  if not found then
    raise exception 'OPS_ADMIN_NOT_FOUND' using errcode = 'P0002';
  end if;

  if p_next_role not in ('owner', 'operations_admin', 'support', 'billing',
                         'readonly') then
    v_issues := array_append(v_issues, 'invalid_role');
  end if;

  -- **自分自身の Role は変えられない。**
  if v_row.user_id = auth.uid() then
    v_issues := array_append(v_issues, 'self_change_forbidden');
  end if;

  if v_row.role = p_next_role then
    v_issues := array_append(v_issues, 'no_change');
  end if;

  -- **最終 Active Owner を降格できない。**
  if v_row.role = 'owner' and p_next_role <> 'owner' and v_row.is_active
     and public.count_active_owners() <= 1 then
    v_issues := array_append(v_issues, 'last_owner_protected');
  end if;

  -- owner 昇格 / 降格は二者承認。
  if p_next_role = 'owner' or v_row.role = 'owner' then
    v_requires_approval := true;
  end if;

  return jsonb_build_object(
    'adminUserId', v_row.user_id,
    'displayName', v_row.display_name,
    'currentRole', v_row.role,
    'nextRole', p_next_role,
    'version', v_row.access_version,
    'requiresTwoPersonApproval', v_requires_approval,
    'issues', to_jsonb(v_issues),
    'canProceed', array_length(v_issues, 1) is null
  );
end;
$$;

revoke all on function public.preview_ops_admin_role_change(uuid, text)
  from public, anon;
grant execute on function public.preview_ops_admin_role_change(uuid, text)
  to authenticated;
grant execute on function public.preview_ops_admin_role_change(uuid, text)
  to service_role;

-- 通常 Role 間の変更（owner を含まない）。
create or replace function public.execute_ops_admin_role_change(
  p_admin_user_id uuid,
  p_next_role text,
  p_reason_code text,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.admin_users%rowtype;
  v_version integer;
begin
  perform public.admin_require('admin.manage');

  if p_next_role not in ('operations_admin', 'support', 'billing',
                         'readonly') then
    -- owner が絡む変更は二者承認の経路だけ。
    raise exception 'OPS_ADMIN_INVALID_ROLE' using errcode = '22023';
  end if;

  v_row := public.admin_fetch_locked(p_admin_user_id, p_expected_version);

  if v_row.user_id = auth.uid() then
    raise exception 'OPS_ADMIN_SELF_CHANGE_FORBIDDEN' using errcode = '42501';
  end if;
  -- **最終 Active Owner を降格できない。**
  if v_row.role = 'owner' then
    raise exception 'OPS_ADMIN_LAST_OWNER_PROTECTED' using errcode = '42501';
  end if;

  update public.admin_users
  set role = p_next_role,
      role_changed_at = now(),
      role_changed_by = auth.uid(),
      -- **Role 変更後は access_version を加算して即時反映する。**
      -- JWT へ Role を埋め込まないため、次の RPC から新 Role が効く。
      access_version = access_version + 1
  where user_id = p_admin_user_id
  returning access_version into v_version;

  perform public.record_admin_security_event(
    p_admin_user_id, 'role_changed', 'success', nullif(p_reason_code, ''),
    jsonb_build_object('roleBefore', v_row.role, 'roleAfter', p_next_role));

  perform public.log_admin_audit(
    'admin.role_changed', 'success', 'admin_users',
    left(p_admin_user_id::text, 8), nullif(p_reason_code, ''),
    jsonb_build_object('role', v_row.role),
    jsonb_build_object('role', p_next_role, 'accessVersion', v_version),
    null, null);

  return jsonb_build_object('role', p_next_role, 'version', v_version);
end;
$$;

revoke all on function public.execute_ops_admin_role_change(
  uuid, text, text, integer) from public, anon;
grant execute on function public.execute_ops_admin_role_change(
  uuid, text, text, integer) to authenticated;
grant execute on function public.execute_ops_admin_role_change(
  uuid, text, text, integer) to service_role;

-- ------------------------------------------------------------
-- 13. Change Request（二者承認）
-- ------------------------------------------------------------
create or replace function public.request_ops_admin_change(
  p_admin_user_id uuid,
  p_change_type text,
  p_reason_code text,
  p_reason_note text,
  p_after_snapshot jsonb
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.admin_users%rowtype;
  v_public_id text;
  v_id uuid;
begin
  -- MFA 復旧は owner のみ（admin.manage は owner だけが持つ）。
  perform public.admin_require('admin.manage');
  perform public.assert_no_sensitive_text('reason_note', p_reason_note);

  select * into v_row from public.admin_users where user_id = p_admin_user_id;
  if not found then
    raise exception 'OPS_ADMIN_NOT_FOUND' using errcode = 'P0002';
  end if;

  -- **対象本人は申請できない。**
  if v_row.user_id = auth.uid() then
    raise exception 'OPS_ADMIN_SELF_CHANGE_FORBIDDEN' using errcode = '42501';
  end if;

  if p_change_type = 'demote_owner' then
    -- **最終 Active Owner を降格できない。**
    if v_row.role = 'owner' and v_row.is_active
       and public.count_active_owners() <= 1 then
      raise exception 'OPS_ADMIN_LAST_OWNER_PROTECTED' using errcode = '42501';
    end if;
  end if;

  if p_change_type = 'promote_to_owner' and v_row.role = 'owner' then
    raise exception 'OPS_ADMIN_INVALID_ROLE' using errcode = '22023';
  end if;

  if exists (
    select 1 from public.admin_change_requests
    where target_admin_user_id = p_admin_user_id
      and change_type = p_change_type and status = 'pending'
  ) then
    raise exception 'OPS_ADMIN_VERSION_CONFLICT' using errcode = '40001';
  end if;

  v_public_id := public.generate_admin_public_id('ADM-CHG');

  insert into public.admin_change_requests (
    public_id, target_admin_user_id, change_type, before_snapshot,
    after_snapshot, reason_code, reason_note, status, requested_by
  ) values (
    v_public_id, p_admin_user_id, p_change_type,
    jsonb_build_object('role', v_row.role, 'isActive', v_row.is_active,
                       'mfaVerified', v_row.mfa_verified),
    p_after_snapshot, p_reason_code, left(p_reason_note, 300), 'pending',
    auth.uid()
  ) returning id into v_id;

  perform public.log_admin_audit(
    case p_change_type
      when 'promote_to_owner' then 'admin.owner_promotion_requested'
      when 'reactivate_admin' then 'admin.reactivation_requested'
      when 'mfa_factor_reset' then 'admin.mfa_reset_requested'
      else 'admin.role_change_requested' end,
    'success', 'admin_change_requests', v_public_id,
    nullif(p_reason_note, ''),
    jsonb_build_object('role', v_row.role, 'isActive', v_row.is_active),
    jsonb_build_object('changeType', p_change_type,
                       'reasonCode', p_reason_code),
    null, null);

  return jsonb_build_object('id', v_id, 'publicId', v_public_id, 'version', 1);
end;
$$;

revoke all on function public.request_ops_admin_change(
  uuid, text, text, text, jsonb) from public, anon;
grant execute on function public.request_ops_admin_change(
  uuid, text, text, text, jsonb) to authenticated;
grant execute on function public.request_ops_admin_change(
  uuid, text, text, text, jsonb) to service_role;

-- 承認。**申請者本人・対象本人は承認できない。**
create or replace function public.approve_ops_admin_change(
  p_change_request_id uuid,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_req public.admin_change_requests%rowtype;
  v_version integer;
begin
  perform public.admin_require('admin.manage');

  select * into v_req from public.admin_change_requests
  where id = p_change_request_id for update;
  if not found then
    raise exception 'OPS_ADMIN_NOT_FOUND' using errcode = 'P0002';
  end if;
  if p_expected_version is null
     or v_req.current_version is distinct from p_expected_version then
    raise exception 'OPS_ADMIN_VERSION_CONFLICT' using errcode = '40001';
  end if;
  if v_req.status <> 'pending' then
    raise exception 'OPS_ADMIN_UNEXPECTED' using errcode = '22023';
  end if;
  if v_req.expires_at <= now() then
    update public.admin_change_requests
    set status = 'expired', current_version = current_version + 1
    where id = p_change_request_id;
    raise exception 'OPS_ADMIN_UNEXPECTED' using errcode = '22023';
  end if;

  -- **自己承認の禁止**（申請者本人・対象本人のどちらも不可）。
  if v_req.requested_by = auth.uid()
     or v_req.target_admin_user_id = auth.uid() then
    raise exception 'OPS_ADMIN_SELF_APPROVAL_FORBIDDEN' using errcode = '42501';
  end if;

  update public.admin_change_requests
  set status = 'approved', reviewed_by = auth.uid(), reviewed_at = now(),
      current_version = current_version + 1
  where id = p_change_request_id
  returning current_version into v_version;

  return jsonb_build_object('status', 'approved', 'version', v_version);
end;
$$;

revoke all on function public.approve_ops_admin_change(uuid, integer)
  from public, anon;
grant execute on function public.approve_ops_admin_change(uuid, integer)
  to authenticated;
grant execute on function public.approve_ops_admin_change(uuid, integer)
  to service_role;

create or replace function public.reject_ops_admin_change(
  p_change_request_id uuid,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_req public.admin_change_requests%rowtype;
  v_version integer;
begin
  perform public.admin_require('admin.manage');

  select * into v_req from public.admin_change_requests
  where id = p_change_request_id for update;
  if not found then
    raise exception 'OPS_ADMIN_NOT_FOUND' using errcode = 'P0002';
  end if;
  if p_expected_version is null
     or v_req.current_version is distinct from p_expected_version then
    raise exception 'OPS_ADMIN_VERSION_CONFLICT' using errcode = '40001';
  end if;
  if v_req.requested_by = auth.uid() then
    raise exception 'OPS_ADMIN_SELF_APPROVAL_FORBIDDEN' using errcode = '42501';
  end if;

  update public.admin_change_requests
  set status = 'rejected', reviewed_by = auth.uid(), reviewed_at = now(),
      current_version = current_version + 1
  where id = p_change_request_id
  returning current_version into v_version;

  return jsonb_build_object('status', 'rejected', 'version', v_version);
end;
$$;

revoke all on function public.reject_ops_admin_change(uuid, integer)
  from public, anon;
grant execute on function public.reject_ops_admin_change(uuid, integer)
  to authenticated;
grant execute on function public.reject_ops_admin_change(uuid, integer)
  to service_role;

-- 承認済みの owner 昇格 / 降格を実行する。
create or replace function public.execute_ops_admin_owner_change(
  p_change_request_id uuid,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_req public.admin_change_requests%rowtype;
  v_row public.admin_users%rowtype;
  v_next_role text;
  v_version integer;
begin
  perform public.admin_require('admin.manage');

  select * into v_req from public.admin_change_requests
  where id = p_change_request_id for update;
  if not found then
    raise exception 'OPS_ADMIN_NOT_FOUND' using errcode = 'P0002';
  end if;
  if v_req.status <> 'approved' then
    raise exception 'OPS_ADMIN_SELF_APPROVAL_FORBIDDEN' using errcode = '42501';
  end if;
  if v_req.change_type not in ('promote_to_owner', 'demote_owner') then
    raise exception 'OPS_ADMIN_UNEXPECTED' using errcode = '22023';
  end if;
  -- **承認者が申請者と別であることを実行時にも再確認する。**
  if v_req.reviewed_by is null or v_req.reviewed_by = v_req.requested_by then
    raise exception 'OPS_ADMIN_SELF_APPROVAL_FORBIDDEN' using errcode = '42501';
  end if;

  v_row := public.admin_fetch_locked(v_req.target_admin_user_id,
                                     p_expected_version);

  if v_req.change_type = 'promote_to_owner' then
    v_next_role := 'owner';
  else
    v_next_role := coalesce(v_req.after_snapshot ->> 'role',
                            'operations_admin');
    if v_next_role not in ('operations_admin', 'support', 'billing',
                           'readonly') then
      raise exception 'OPS_ADMIN_INVALID_ROLE' using errcode = '22023';
    end if;
    -- **最終 Active Owner を降格できない。**
    if v_row.role = 'owner' and v_row.is_active
       and public.count_active_owners() <= 1 then
      raise exception 'OPS_ADMIN_LAST_OWNER_PROTECTED' using errcode = '42501';
    end if;
  end if;

  update public.admin_users
  set role = v_next_role,
      role_changed_at = now(),
      role_changed_by = auth.uid(),
      access_version = access_version + 1
  where user_id = v_row.user_id
  returning access_version into v_version;

  update public.admin_change_requests
  set status = 'executed', executed_at = now(),
      current_version = current_version + 1
  where id = p_change_request_id;

  perform public.record_admin_security_event(
    v_row.user_id,
    case when v_next_role = 'owner' then 'owner_promoted'
         else 'owner_demoted' end,
    'success', v_req.reason_code,
    jsonb_build_object('roleBefore', v_row.role, 'roleAfter', v_next_role,
                       'changeRequestPublicId', v_req.public_id));

  perform public.log_admin_audit(
    case when v_next_role = 'owner' then 'admin.owner_promoted'
         else 'admin.owner_demoted' end,
    'success', 'admin_users', left(v_row.user_id::text, 8), v_req.reason_note,
    jsonb_build_object('role', v_row.role),
    jsonb_build_object('role', v_next_role, 'accessVersion', v_version,
                       'changeRequestPublicId', v_req.public_id),
    null, null);

  return jsonb_build_object('role', v_next_role, 'version', v_version);
end;
$$;

revoke all on function public.execute_ops_admin_owner_change(uuid, integer)
  from public, anon;
grant execute on function public.execute_ops_admin_owner_change(uuid, integer)
  to authenticated;
grant execute on function public.execute_ops_admin_owner_change(uuid, integer)
  to service_role;

-- ------------------------------------------------------------
-- 14. 緊急無効化
--
-- **DB の is_active = false を先に確定する。**
-- Auth Ban はその後に Edge Function が実行し、
-- **失敗しても Active へは戻さない。**
-- ------------------------------------------------------------
create or replace function public.disable_ops_admin(
  p_admin_user_id uuid,
  p_reason_code text,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.admin_users%rowtype;
  v_version integer;
begin
  perform public.admin_require('admin.manage');

  if p_reason_code not in ('employment_ended', 'role_changed',
                           'security_incident', 'account_compromise',
                           'mfa_lost', 'inactive_account', 'access_review',
                           'manual_emergency') then
    raise exception 'OPS_ADMIN_UNEXPECTED' using errcode = '22023';
  end if;

  v_row := public.admin_fetch_locked(p_admin_user_id, p_expected_version);

  -- **自分自身は無効化できない。**
  if v_row.user_id = auth.uid() then
    raise exception 'OPS_ADMIN_SELF_CHANGE_FORBIDDEN' using errcode = '42501';
  end if;
  -- **最終 Active Owner は無効化できない。**
  if v_row.role = 'owner' and v_row.is_active
     and public.count_active_owners() <= 1 then
    raise exception 'OPS_ADMIN_LAST_OWNER_PROTECTED' using errcode = '42501';
  end if;

  -- **ここで管理権限は即時停止する**（has_admin_permission が毎回見る）。
  -- Access Token が残っていても管理操作は直ちに拒否される。
  update public.admin_users
  set is_active = false,
      disabled_at = now(),
      disabled_by = auth.uid(),
      disabled_reason_code = p_reason_code,
      access_version = access_version + 1
  where user_id = p_admin_user_id
  returning access_version into v_version;

  perform public.record_admin_security_event(
    p_admin_user_id, 'admin_disabled', 'success', p_reason_code,
    jsonb_build_object('roleBefore', v_row.role, 'activeBefore', true));

  perform public.log_admin_audit(
    'admin.disabled', 'success', 'admin_users',
    left(p_admin_user_id::text, 8), p_reason_code,
    jsonb_build_object('isActive', true, 'role', v_row.role),
    jsonb_build_object('isActive', false, 'accessVersion', v_version),
    null, null);

  return jsonb_build_object('isActive', false, 'version', v_version);
end;
$$;

revoke all on function public.disable_ops_admin(uuid, text, integer)
  from public, anon;
grant execute on function public.disable_ops_admin(uuid, text, integer)
  to authenticated;
grant execute on function public.disable_ops_admin(uuid, text, integer)
  to service_role;

-- Auth Ban の結果だけを記録する（**Active 状態は変えない**）。
create or replace function public.record_ops_admin_auth_ban(
  p_admin_user_id uuid,
  p_actor_user_id uuid,
  p_operation text,
  p_succeeded boolean,
  p_failure_code text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_state text;
begin
  if p_operation not in ('ban', 'unban') then
    raise exception 'OPS_ADMIN_UNEXPECTED' using errcode = '22023';
  end if;

  v_state := case
    when p_operation = 'ban' and p_succeeded then 'banned'
    when p_operation = 'ban' then 'ban_failed'
    when p_succeeded then 'none'
    else 'unban_failed' end;

  -- **is_active は触らない。** Ban の成否で管理権限を戻さない。
  update public.admin_users
  set auth_ban_state = v_state,
      auth_ban_attempted_at = now()
  where user_id = p_admin_user_id;

  insert into public.admin_security_events (
    target_admin_user_id, event_type, result_status, reason_code,
    safe_metadata, actor_user_id
  ) values (
    p_admin_user_id,
    case
      when p_operation = 'ban' and p_succeeded then 'auth_ban_succeeded'
      when p_operation = 'ban' then 'auth_ban_failed'
      when p_succeeded then 'auth_unban_succeeded'
      else 'auth_unban_failed' end,
    case when p_succeeded then 'success' else 'failure' end,
    nullif(p_failure_code, ''),
    jsonb_build_object('operation', p_operation, 'banState', v_state),
    p_actor_user_id
  );

  return jsonb_build_object('authBanState', v_state);
end;
$$;

revoke all on function public.record_ops_admin_auth_ban(
  uuid, uuid, text, boolean, text) from public, anon, authenticated;
grant execute on function public.record_ops_admin_auth_ban(
  uuid, uuid, text, boolean, text) to service_role;

-- ------------------------------------------------------------
-- 15. 再有効化（二者承認）
--
-- **Auth Unban が失敗したら Active にしない。**
-- そのため Edge Function が Unban に成功したときだけこの RPC を呼ぶ。
-- ------------------------------------------------------------
create or replace function public.reactivate_ops_admin(
  p_change_request_id uuid,
  p_actor_user_id uuid,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_req public.admin_change_requests%rowtype;
  v_row public.admin_users%rowtype;
  v_version integer;
begin
  select * into v_req from public.admin_change_requests
  where id = p_change_request_id for update;
  if not found then
    raise exception 'OPS_ADMIN_NOT_FOUND' using errcode = 'P0002';
  end if;
  if v_req.change_type <> 'reactivate_admin' then
    raise exception 'OPS_ADMIN_UNEXPECTED' using errcode = '22023';
  end if;
  -- **二者承認が済んでいないと再有効化できない。**
  if v_req.status <> 'approved' then
    raise exception 'OPS_ADMIN_REACTIVATION_APPROVAL_REQUIRED'
      using errcode = '42501';
  end if;
  if v_req.reviewed_by is null or v_req.reviewed_by = v_req.requested_by then
    raise exception 'OPS_ADMIN_SELF_APPROVAL_FORBIDDEN' using errcode = '42501';
  end if;

  v_row := public.admin_fetch_locked(v_req.target_admin_user_id,
                                     p_expected_version);

  update public.admin_users
  set is_active = true,
      reactivated_at = now(),
      reactivated_by = p_actor_user_id,
      disabled_reason_code = null,
      auth_ban_state = 'none',
      access_version = access_version + 1
  where user_id = v_row.user_id
  returning access_version into v_version;

  update public.admin_change_requests
  set status = 'executed', executed_at = now(),
      current_version = current_version + 1
  where id = p_change_request_id;

  perform public.record_admin_security_event(
    v_row.user_id, 'admin_reactivated', 'success', v_req.reason_code,
    jsonb_build_object('changeRequestPublicId', v_req.public_id,
                       'mfaVerified', v_row.mfa_verified));

  return jsonb_build_object('isActive', true, 'version', v_version,
                            'mfaVerified', v_row.mfa_verified);
end;
$$;

revoke all on function public.reactivate_ops_admin(uuid, uuid, integer)
  from public, anon, authenticated;
grant execute on function public.reactivate_ops_admin(uuid, uuid, integer)
  to service_role;

-- ------------------------------------------------------------
-- 16. MFA 復旧（二者承認）
--
-- **auth.mfa_factors を直接 DELETE しない。**
-- Factor の削除は Edge Function が Auth Admin API で行う。
-- ここは「対象を無効化して復旧を許可する」DB 状態だけを扱う。
-- ------------------------------------------------------------
create or replace function public.begin_ops_admin_mfa_reset(
  p_change_request_id uuid,
  p_actor_user_id uuid
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_req public.admin_change_requests%rowtype;
  v_row public.admin_users%rowtype;
begin
  select * into v_req from public.admin_change_requests
  where id = p_change_request_id for update;
  if not found then
    raise exception 'OPS_ADMIN_NOT_FOUND' using errcode = 'P0002';
  end if;
  if v_req.change_type <> 'mfa_factor_reset' then
    raise exception 'OPS_ADMIN_UNEXPECTED' using errcode = '22023';
  end if;
  -- **二者承認が済んでいないと実行できない。**
  if v_req.status <> 'approved' then
    raise exception 'OPS_ADMIN_MFA_RESET_APPROVAL_REQUIRED'
      using errcode = '42501';
  end if;
  if v_req.reviewed_by is null or v_req.reviewed_by = v_req.requested_by then
    raise exception 'OPS_ADMIN_SELF_APPROVAL_FORBIDDEN' using errcode = '42501';
  end if;

  select * into v_row from public.admin_users
  where user_id = v_req.target_admin_user_id for update;
  if not found then
    raise exception 'OPS_ADMIN_NOT_FOUND' using errcode = 'P0002';
  end if;

  -- **復旧の間は必ず無効状態にする**（削除後も無効を維持する）。
  update public.admin_users
  set is_active = false,
      disabled_at = coalesce(disabled_at, now()),
      disabled_by = p_actor_user_id,
      disabled_reason_code = 'mfa_lost',
      mfa_verified = false,
      mfa_verified_at = null,
      access_version = access_version + 1
  where user_id = v_row.user_id;

  return jsonb_build_object(
    'targetAdminUserId', v_row.user_id,
    'changeRequestPublicId', v_req.public_id,
    'reasonCode', v_req.reason_code);
end;
$$;

revoke all on function public.begin_ops_admin_mfa_reset(uuid, uuid)
  from public, anon, authenticated;
grant execute on function public.begin_ops_admin_mfa_reset(uuid, uuid)
  to service_role;

-- Factor 削除の結果を記録する（**Factor ID は受け取らない。件数だけ**）。
create or replace function public.complete_ops_admin_mfa_reset(
  p_change_request_id uuid,
  p_actor_user_id uuid,
  p_deleted_factor_count integer,
  p_succeeded boolean,
  p_failure_code text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_req public.admin_change_requests%rowtype;
begin
  select * into v_req from public.admin_change_requests
  where id = p_change_request_id for update;
  if not found then
    raise exception 'OPS_ADMIN_NOT_FOUND' using errcode = 'P0002';
  end if;

  update public.admin_change_requests
  set status = case when p_succeeded then 'executed' else 'failed' end,
      executed_at = case when p_succeeded then now() else executed_at end,
      failure_code = nullif(p_failure_code, ''),
      current_version = current_version + 1
  where id = p_change_request_id;

  insert into public.admin_security_events (
    target_admin_user_id, event_type, result_status, reason_code,
    safe_metadata, actor_user_id
  ) values (
    v_req.target_admin_user_id,
    case when p_succeeded then 'mfa_factor_deleted' else 'mfa_reset_failed' end,
    case when p_succeeded then 'success' else 'failure' end,
    nullif(p_failure_code, ''),
    -- **Factor ID は入れない。件数だけ。**
    jsonb_build_object('deletedFactorCount',
                       coalesce(p_deleted_factor_count, 0),
                       'changeRequestPublicId', v_req.public_id),
    p_actor_user_id
  );

  return jsonb_build_object('succeeded', coalesce(p_succeeded, false),
                            'deletedFactorCount',
                            coalesce(p_deleted_factor_count, 0));
end;
$$;

revoke all on function public.complete_ops_admin_mfa_reset(
  uuid, uuid, integer, boolean, text) from public, anon, authenticated;
grant execute on function public.complete_ops_admin_mfa_reset(
  uuid, uuid, integer, boolean, text) to service_role;

-- ------------------------------------------------------------
-- 17. アクセスレビュー
--
-- **Review Item だけで Role を自動変更しない。**
-- Role 変更・無効化は通常の Operation を通す。
-- ------------------------------------------------------------
create or replace function public.get_ops_access_reviews()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case when public.has_admin_permission('admin.read') then
    coalesce(jsonb_agg(row_to_json(t) order by t."dueAt" desc), '[]'::jsonb)
  else null end
  from (
    select r.id,
           r.public_id as "publicId",
           r.review_period as "reviewPeriod",
           r.status,
           r.current_version as "version",
           to_char(r.due_at at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "dueAt",
           (r.due_at < now() and r.status <> 'completed') as "isOverdue",
           (select count(*)::integer from public.admin_access_review_items i
            where i.review_id = r.id) as "itemCount",
           (select count(*)::integer from public.admin_access_review_items i
            where i.review_id = r.id and i.decision is not null)
             as "decidedCount",
           r.created_by = auth.uid() as "isOwnReview"
    from public.admin_access_reviews r
    order by r.due_at desc
    limit 50
  ) t;
$$;

revoke all on function public.get_ops_access_reviews() from public, anon;
grant execute on function public.get_ops_access_reviews() to authenticated;
grant execute on function public.get_ops_access_reviews() to service_role;

create or replace function public.get_ops_access_review(p_review_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_row public.admin_access_reviews%rowtype;
begin
  perform public.admin_require('admin.read');

  select * into v_row from public.admin_access_reviews where id = p_review_id;
  if not found then
    raise exception 'OPS_ADMIN_NOT_FOUND' using errcode = 'P0002';
  end if;

  return jsonb_build_object(
    'id', v_row.id,
    'publicId', v_row.public_id,
    'reviewPeriod', v_row.review_period,
    'status', v_row.status,
    'version', v_row.current_version,
    'dueAt', to_char(v_row.due_at at time zone 'utc',
                     'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'isOverdue', v_row.due_at < now() and v_row.status <> 'completed',
    'submittedAt', to_char(v_row.submitted_at at time zone 'utc',
                           'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'approvedAt', to_char(v_row.approved_at at time zone 'utc',
                          'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    -- **作成者は最終承認できない。**
    'isOwnReview', v_row.created_by = auth.uid(),
    'items', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', i.id,
        'adminUserId', i.admin_user_id,
        'displayName', (select a.display_name from public.admin_users a
                        where a.user_id = i.admin_user_id),
        'roleSnapshot', i.role_snapshot,
        'activeSnapshot', i.active_snapshot,
        'lastSeenSnapshot', to_char(i.last_seen_snapshot at time zone 'utc',
                                    'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
        'decision', i.decision,
        'proposedRole', i.proposed_role,
        'reasonCode', i.reason_code,
        'note', i.note,
        'reviewedAt', to_char(i.reviewed_at at time zone 'utc',
                              'YYYY-MM-DD"T"HH24:MI:SS"Z"')
      ) order by i.role_snapshot, i.admin_user_id)
      from public.admin_access_review_items i
      where i.review_id = p_review_id
    ), '[]'::jsonb)
  );
end;
$$;

revoke all on function public.get_ops_access_review(uuid) from public, anon;
grant execute on function public.get_ops_access_review(uuid) to authenticated;
grant execute on function public.get_ops_access_review(uuid) to service_role;

create or replace function public.create_ops_access_review(
  p_review_period text,
  p_due_at timestamptz
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
  v_public_id text;
begin
  perform public.admin_require('admin.access_review');

  if p_review_period !~ '^[0-9]{4}-Q[1-4]$' then
    raise exception 'OPS_ADMIN_UNEXPECTED' using errcode = '22023';
  end if;
  if p_due_at is null or p_due_at <= now() then
    raise exception 'OPS_ADMIN_UNEXPECTED' using errcode = '22023';
  end if;

  v_public_id := public.generate_admin_public_id('ADM-REV');

  insert into public.admin_access_reviews (
    public_id, review_period, status, due_at, created_by
  ) values (
    v_public_id, p_review_period, 'in_progress', p_due_at, auth.uid()
  ) returning id into v_id;

  -- Active な管理者を Snapshot する（この時点の Role / Active / Last Seen）。
  insert into public.admin_access_review_items (
    review_id, admin_user_id, role_snapshot, active_snapshot,
    last_seen_snapshot
  )
  select v_id, a.user_id, a.role, a.is_active, a.last_ops_seen_at
  from public.admin_users a
  where a.is_active
  on conflict (review_id, admin_user_id) do nothing;

  perform public.log_admin_audit(
    'admin.access_review_created', 'success', 'admin_access_reviews',
    v_public_id, null, null,
    jsonb_build_object('reviewPeriod', p_review_period), null, null);

  return jsonb_build_object('id', v_id, 'publicId', v_public_id, 'version', 1);
end;
$$;

revoke all on function public.create_ops_access_review(text, timestamptz)
  from public, anon;
grant execute on function public.create_ops_access_review(text, timestamptz)
  to authenticated;
grant execute on function public.create_ops_access_review(text, timestamptz)
  to service_role;

-- Review Item の判断を記録する。**ここで Role は変更しない。**
create or replace function public.set_ops_access_review_item(
  p_item_id uuid,
  p_decision text,
  p_proposed_role text,
  p_reason_code text,
  p_note text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_item public.admin_access_review_items%rowtype;
  v_review public.admin_access_reviews%rowtype;
begin
  perform public.admin_require('admin.access_review');
  perform public.assert_no_sensitive_text('note', p_note);

  select * into v_item from public.admin_access_review_items
  where id = p_item_id for update;
  if not found then
    raise exception 'OPS_ADMIN_NOT_FOUND' using errcode = 'P0002';
  end if;

  select * into v_review from public.admin_access_reviews
  where id = v_item.review_id;
  if v_review.status not in ('draft', 'in_progress', 'overdue') then
    raise exception 'OPS_ADMIN_UNEXPECTED' using errcode = '22023';
  end if;

  if p_decision not in ('retain', 'change_role', 'disable',
                        'needs_followup') then
    raise exception 'OPS_ADMIN_UNEXPECTED' using errcode = '22023';
  end if;
  if p_decision = 'change_role' and p_proposed_role is null then
    raise exception 'OPS_ADMIN_UNEXPECTED' using errcode = '22023';
  end if;

  -- **判断を記録するだけ。Role 変更・無効化は通常 Operation で行う。**
  update public.admin_access_review_items
  set decision = p_decision,
      proposed_role = case when p_decision = 'change_role'
                           then p_proposed_role else null end,
      reason_code = nullif(p_reason_code, ''),
      note = left(p_note, 300),
      reviewed_by = auth.uid(),
      reviewed_at = now()
  where id = p_item_id;

  return jsonb_build_object('decision', p_decision);
end;
$$;

revoke all on function public.set_ops_access_review_item(
  uuid, text, text, text, text) from public, anon;
grant execute on function public.set_ops_access_review_item(
  uuid, text, text, text, text) to authenticated;
grant execute on function public.set_ops_access_review_item(
  uuid, text, text, text, text) to service_role;

create or replace function public.submit_ops_access_review(
  p_review_id uuid,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.admin_access_reviews%rowtype;
  v_undecided integer;
  v_version integer;
begin
  perform public.admin_require('admin.access_review');

  select * into v_row from public.admin_access_reviews
  where id = p_review_id for update;
  if not found then
    raise exception 'OPS_ADMIN_NOT_FOUND' using errcode = 'P0002';
  end if;
  if p_expected_version is null
     or v_row.current_version is distinct from p_expected_version then
    raise exception 'OPS_ADMIN_VERSION_CONFLICT' using errcode = '40001';
  end if;

  select count(*)::integer into v_undecided
  from public.admin_access_review_items
  where review_id = p_review_id and decision is null;
  if v_undecided > 0 then
    raise exception 'OPS_ADMIN_ACCESS_REVIEW_INCOMPLETE' using errcode = '22023';
  end if;

  update public.admin_access_reviews
  set status = 'pending_approval', submitted_by = auth.uid(),
      submitted_at = now(), current_version = current_version + 1
  where id = p_review_id
  returning current_version into v_version;

  perform public.log_admin_audit(
    'admin.access_review_submitted', 'success', 'admin_access_reviews',
    v_row.public_id, null, null,
    jsonb_build_object('reviewPeriod', v_row.review_period), null, null);

  return jsonb_build_object('status', 'pending_approval', 'version', v_version);
end;
$$;

revoke all on function public.submit_ops_access_review(uuid, integer)
  from public, anon;
grant execute on function public.submit_ops_access_review(uuid, integer)
  to authenticated;
grant execute on function public.submit_ops_access_review(uuid, integer)
  to service_role;

-- 承認して完了にする。**作成者は最終承認できない。**
create or replace function public.approve_ops_access_review(
  p_review_id uuid,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.admin_access_reviews%rowtype;
  v_version integer;
begin
  perform public.admin_require('admin.access_review');

  select * into v_row from public.admin_access_reviews
  where id = p_review_id for update;
  if not found then
    raise exception 'OPS_ADMIN_NOT_FOUND' using errcode = 'P0002';
  end if;
  if p_expected_version is null
     or v_row.current_version is distinct from p_expected_version then
    raise exception 'OPS_ADMIN_VERSION_CONFLICT' using errcode = '40001';
  end if;
  if v_row.status <> 'pending_approval' then
    raise exception 'OPS_ADMIN_ACCESS_REVIEW_INCOMPLETE' using errcode = '22023';
  end if;
  -- **作成者は最終承認できない。**
  if v_row.created_by = auth.uid() then
    raise exception 'OPS_ADMIN_SELF_APPROVAL_FORBIDDEN' using errcode = '42501';
  end if;

  update public.admin_access_reviews
  set status = 'completed', approved_by = auth.uid(), approved_at = now(),
      current_version = current_version + 1
  where id = p_review_id
  returning current_version into v_version;

  -- レビュー済み時刻を対象管理者へ反映する（Role は変えない）。
  update public.admin_users a
  set last_access_reviewed_at = now()
  from public.admin_access_review_items i
  where i.review_id = p_review_id and i.admin_user_id = a.user_id;

  perform public.record_admin_security_event(
    null, 'access_review_completed', 'success', null,
    jsonb_build_object('reviewPublicId', v_row.public_id,
                       'reviewPeriod', v_row.review_period));

  perform public.log_admin_audit(
    'admin.access_review_completed', 'success', 'admin_access_reviews',
    v_row.public_id, null,
    jsonb_build_object('status', v_row.status),
    jsonb_build_object('status', 'completed'), null, null);

  return jsonb_build_object('status', 'completed', 'version', v_version);
end;
$$;

revoke all on function public.approve_ops_access_review(uuid, integer)
  from public, anon;
grant execute on function public.approve_ops_access_review(uuid, integer)
  to authenticated;
grant execute on function public.approve_ops_access_review(uuid, integer)
  to service_role;
