-- =============================================================
-- CLOSETTA Phase OPS-7 : リリース管理・更新ポリシー・チェックリスト
--
-- 監査で確認した最新番号 0036 の次として 0037 を採番した。
-- **既存 migration は書き換えない**。
--
-- 方針:
--   1. **Ops の Release 状態は実ストアの状態ではない。**
--      「公開済み」と記録しても、実際にストアで公開されたことにはならない
--   2. App Store Connect / Google Play / Codemagic の API は使わない。
--      submitted 以降はすべて **人が確認して記録した値**
--   3. 証明書 / 署名鍵 / Provisioning Profile / Store Credential /
--      API Token を保存しない（**列そのものを作らない**）
--   4. 任意 URL を保存しない。Store URL も保存しない
--      （アプリは Platform 固定設定から解決する）
--   5. Release 作成者と必須更新 Policy 作成者の **自己承認を禁止**
--   6. required 更新には Store 公開確認・別管理者承認・
--      minimum_build_number・Grace 期間を **すべて必須**にする
--   7. Version 判定は Build Number（整数）で行う。
--      Version 文字列の辞書順比較はしない
--   8. Public Snapshot に Internal 情報・Admin ID・Commit・
--      Store Reference を含めない
--
-- 冪等に書く。
-- =============================================================

-- ------------------------------------------------------------
-- 1. Permission 追加（0028 のカタログへ足す）
--
-- 既存: release.read / release.write
-- ------------------------------------------------------------
insert into public.admin_permissions (permission_key, description) values
  ('release.approve',       'リリース・必須更新の承認（作成者本人は不可）'),
  ('release.policy.write',  '更新ポリシーの作成・編集'),
  ('release.store.confirm', 'ストア公開確認の記録')
on conflict (permission_key) do update
  set description = excluded.description;

-- Role への割当（指示書 §3）。
--   owner            : 全 Release 権限
--   operations_admin : read / write / store.confirm
--   support / billing / readonly : read
insert into public.admin_role_permissions (role, permission_key) values
  ('owner', 'release.approve'),
  ('owner', 'release.policy.write'),
  ('owner', 'release.store.confirm'),
  ('operations_admin', 'release.store.confirm'),
  ('support', 'release.read'),
  ('billing', 'release.read')
on conflict (role, permission_key) do nothing;

-- ------------------------------------------------------------
-- 2. 共通ヘルパー
-- ------------------------------------------------------------

-- Permission + AAL2 をまとめて要求する。
create or replace function public.release_require(p_permission_key text)
returns void
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.has_admin_permission(p_permission_key) then
    raise exception 'OPS_RELEASE_FORBIDDEN' using errcode = '42501';
  end if;
end;
$$;

revoke all on function public.release_require(text) from public, anon;
grant execute on function public.release_require(text) to authenticated;
grant execute on function public.release_require(text) to service_role;

-- 公開文面に HTML / 画像 / 外部 URL を入れさせない。
create or replace function public.release_assert_safe_text(p_text text)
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
    raise exception 'OPS_RELEASE_INVALID_CONTENT' using errcode = '22023';
  end if;
  if p_text ~* '(https?://|www\.|data:|javascript:)' then
    raise exception 'OPS_RELEASE_INVALID_CONTENT' using errcode = '22023';
  end if;
  if p_text ~ '!\[' then
    raise exception 'OPS_RELEASE_INVALID_CONTENT' using errcode = '22023';
  end if;
end;
$$;

revoke all on function public.release_assert_safe_text(text) from public, anon;
grant execute on function public.release_assert_safe_text(text) to authenticated;
grant execute on function public.release_assert_safe_text(text) to service_role;

-- 公開 ID の採番（衝突したら再試行）。
create or replace function public.generate_release_public_id(p_prefix text)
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
  if p_prefix not in ('REL', 'UPD') then
    raise exception 'OPS_RELEASE_UNEXPECTED' using errcode = '22023';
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
    if p_prefix = 'REL' then
      if not exists (
        select 1 from public.app_releases where public_id = v_candidate
      ) then
        return v_candidate;
      end if;
    else
      if not exists (
        select 1 from public.app_update_policies where public_id = v_candidate
      ) then
        return v_candidate;
      end if;
    end if;
  end loop;
  raise exception 'OPS_RELEASE_UNEXPECTED' using errcode = 'P0001';
end;
$$;

revoke all on function public.generate_release_public_id(text)
  from public, anon, authenticated;
grant execute on function public.generate_release_public_id(text)
  to service_role;

-- ------------------------------------------------------------
-- 3. app_releases
--
-- **保存しない**: 証明書 / 署名鍵 / Provisioning Profile /
-- Store Credential / API Token / Build Log 全文 / 任意 URL /
-- Store URL / Screenshot。列そのものを作らない。
-- ------------------------------------------------------------
create table if not exists public.app_releases (
  id uuid primary key default gen_random_uuid(),
  public_id text unique not null,
  platform text not null,
  version_name text not null,
  build_number integer not null,
  channel text not null,
  status text not null default 'draft',

  release_title text not null,
  internal_summary text,
  public_release_notes text,

  -- ソース。SHA は hex のみ。URL は入らない。
  source_commit_sha text,
  source_branch text,
  build_provider text,
  build_reference text,
  -- ストア提出の参照はマスク済みの短い文字列だけ。
  store_submission_reference_masked text,

  planned_at timestamptz,
  submitted_at timestamptz,
  approved_at timestamptz,
  store_available_at timestamptz,
  rollout_started_at timestamptz,
  rollout_completed_at timestamptz,
  halted_at timestamptz,
  superseded_at timestamptz,

  created_by uuid references auth.users(id) on delete set null,
  approved_by uuid references auth.users(id) on delete set null,
  store_confirmed_by uuid references auth.users(id) on delete set null,

  current_version integer not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  constraint app_releases_public_id_format
    check (public_id ~ '^REL-[0-9]{8}-[0-9A-Z]{6}$'),
  constraint app_releases_platform_check
    check (platform in ('android', 'ios')),
  -- DB 保存値は小文字固定 Key。表示名は UI 側で持つ。
  constraint app_releases_channel_check
    check (channel in ('internal', 'closed_test', 'testflight', 'production')),
  -- Android で testflight、iOS で closed_test を拒否する。
  constraint app_releases_platform_channel_check
    check (
      (platform <> 'android' or channel <> 'testflight')
      and (platform <> 'ios' or channel <> 'closed_test')
    ),
  constraint app_releases_status_check
    check (status in ('draft', 'qa', 'ready_for_approval', 'approved',
                      'submitted', 'in_review', 'store_approved',
                      'rolling_out', 'live', 'halted', 'rejected',
                      'cancelled', 'superseded')),
  -- SemVer 互換（1.0.0 / 1.0.0-beta.1 / 1.0.0+build まで許す）。
  -- `~` と `||` は同じ優先順位で左結合のため、連結を必ず括弧で包む。
  -- 括弧が無いと `(version_name ~ 'A') || 'B'` と解釈され、
  -- CHECK が boolean ではなく text になって適用に失敗する。
  constraint app_releases_version_name_format
    check (version_name ~ (
      '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)'
      || '(-[0-9A-Za-z.-]{1,30})?(\+[0-9A-Za-z.-]{1,30})?$')),
  constraint app_releases_build_number_range
    check (build_number >= 1 and build_number <= 2147483647),
  constraint app_releases_title_len
    check (length(release_title) between 1 and 120),
  constraint app_releases_internal_summary_len
    check (internal_summary is null or length(internal_summary) <= 2000),
  constraint app_releases_public_notes_len
    check (public_release_notes is null
           or length(public_release_notes) <= 2000),
  -- Commit SHA は hex のみ（URL を入れさせない）。
  constraint app_releases_commit_format
    check (source_commit_sha is null or source_commit_sha ~ '^[0-9a-f]{7,40}$'),
  constraint app_releases_branch_format
    check (source_branch is null
           or source_branch ~ '^[A-Za-z0-9._/-]{1,80}$'),
  constraint app_releases_build_provider_check
    check (build_provider is null
           or build_provider in ('codemagic', 'local', 'xcode_cloud',
                                 'github_actions', 'other')),
  -- Build 参照は短い識別子だけ（URL・Log を入れさせない）。
  constraint app_releases_build_reference_format
    check (build_reference is null
           or build_reference ~ '^[A-Za-z0-9._-]{1,40}$'),
  constraint app_releases_store_reference_format
    check (store_submission_reference_masked is null
           or store_submission_reference_masked ~ '^[A-Za-z0-9*._-]{1,32}$'),

  -- 同一 platform / channel / build_number は 1 件だけ。
  unique (platform, channel, build_number)
);

create index if not exists app_releases_platform_idx
  on public.app_releases(platform, build_number desc);
create index if not exists app_releases_status_idx
  on public.app_releases(status, created_at desc);

drop trigger if exists set_app_releases_updated_at on public.app_releases;
create trigger set_app_releases_updated_at
  before update on public.app_releases
  for each row execute function public.set_updated_at();

-- ------------------------------------------------------------
-- 4. app_release_versions（追記専用の編集履歴）
-- ------------------------------------------------------------
create table if not exists public.app_release_versions (
  id uuid primary key default gen_random_uuid(),
  release_id uuid not null references public.app_releases(id) on delete cascade,
  version integer not null,
  snapshot jsonb not null,
  change_reason text,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),

  unique (release_id, version),
  constraint app_release_versions_reason_len
    check (change_reason is null or length(change_reason) <= 300)
);

create index if not exists app_release_versions_release_idx
  on public.app_release_versions(release_id, version desc);

-- ------------------------------------------------------------
-- 5. release_checklist_templates
--
-- Evidence に任意 URL / Secret / ファイル本文を保存しない。
-- ------------------------------------------------------------
create table if not exists public.release_checklist_templates (
  id uuid primary key default gen_random_uuid(),
  template_key text unique not null,
  category text not null,
  title text not null,
  description text,
  evidence_kind text not null default 'checkbox',
  is_required boolean not null default true,
  applies_to_platform text,
  sort_order integer not null default 0,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),

  constraint release_checklist_templates_key_format
    check (template_key ~ '^[a-z][a-z0-9_]{2,63}$'),
  constraint release_checklist_templates_category_check
    check (category in ('code', 'database', 'edge_functions', 'secrets',
                        'authentication', 'billing', 'ads', 'push', 'ai',
                        'legal', 'privacy', 'qa', 'store', 'monitoring',
                        'rollback', 'operations')),
  constraint release_checklist_templates_evidence_check
    check (evidence_kind in ('checkbox', 'text', 'masked_reference',
                             'timestamp')),
  constraint release_checklist_templates_platform_check
    check (applies_to_platform is null
           or applies_to_platform in ('android', 'ios')),
  constraint release_checklist_templates_title_len
    check (length(title) between 1 and 120)
);

create index if not exists release_checklist_templates_order_idx
  on public.release_checklist_templates(category, sort_order);

-- ------------------------------------------------------------
-- 6. release_checklist_items
-- ------------------------------------------------------------
create table if not exists public.release_checklist_items (
  id uuid primary key default gen_random_uuid(),
  release_id uuid not null references public.app_releases(id) on delete cascade,
  template_key text not null,
  category text not null,
  title text not null,
  evidence_kind text not null default 'checkbox',
  is_required boolean not null default true,
  sort_order integer not null default 0,

  status text not null default 'pending',
  -- 短い記録だけ。URL / Secret / Log 全文は入れない。
  evidence_note text,
  evidence_reference_masked text,
  evidence_at timestamptz,
  waiver_reason text,

  updated_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  unique (release_id, template_key),
  constraint release_checklist_items_status_check
    check (status in ('pending', 'passed', 'failed', 'not_applicable',
                      'waived')),
  constraint release_checklist_items_evidence_check
    check (evidence_kind in ('checkbox', 'text', 'masked_reference',
                             'timestamp')),
  constraint release_checklist_items_note_len
    check (evidence_note is null or length(evidence_note) <= 300),
  constraint release_checklist_items_reference_format
    check (evidence_reference_masked is null
           or evidence_reference_masked ~ '^[A-Za-z0-9*._-]{1,40}$'),
  constraint release_checklist_items_waiver_len
    check (waiver_reason is null or length(waiver_reason) <= 300),
  -- waived には必ず理由を残す。
  constraint release_checklist_items_waiver_reason_required
    check (status <> 'waived' or waiver_reason is not null)
);

create index if not exists release_checklist_items_release_idx
  on public.release_checklist_items(release_id, category, sort_order);

drop trigger if exists set_release_checklist_items_updated_at
  on public.release_checklist_items;
create trigger set_release_checklist_items_updated_at
  before update on public.release_checklist_items
  for each row execute function public.set_updated_at();

-- ------------------------------------------------------------
-- 7. release_approvals
--
-- **requested_by <> reviewed_by を DB で強制する。**
-- ------------------------------------------------------------
create table if not exists public.release_approvals (
  id uuid primary key default gen_random_uuid(),
  approval_type text not null,
  release_id uuid references public.app_releases(id) on delete cascade,
  policy_id uuid,
  status text not null default 'pending',
  requested_by uuid not null references auth.users(id) on delete cascade,
  reviewed_by uuid references auth.users(id) on delete set null,
  request_note text,
  review_note text,
  requested_at timestamptz not null default now(),
  reviewed_at timestamptz,

  constraint release_approvals_type_check
    check (approval_type in ('release', 'required_update_policy',
                             'rollout_resume')),
  constraint release_approvals_status_check
    check (status in ('pending', 'approved', 'rejected', 'cancelled')),
  constraint release_approvals_note_len
    check ((request_note is null or length(request_note) <= 300)
           and (review_note is null or length(review_note) <= 300)),
  -- **自己承認の禁止**（申請者と審査者が同じ行を作らせない）。
  constraint release_approvals_no_self_approval
    check (reviewed_by is null or reviewed_by <> requested_by),
  constraint release_approvals_target_required
    check (release_id is not null or policy_id is not null)
);

create index if not exists release_approvals_release_idx
  on public.release_approvals(release_id, requested_at desc);
create index if not exists release_approvals_policy_idx
  on public.release_approvals(policy_id, requested_at desc);

-- ------------------------------------------------------------
-- 8. app_update_policies
--
-- required には Store 公開確認 / 別管理者承認 /
-- minimum_build_number / Grace 期間を必須にする。
-- **Store URL を保存しない**（アプリは Platform 固定設定から解決する）。
-- ------------------------------------------------------------
create table if not exists public.app_update_policies (
  id uuid primary key default gen_random_uuid(),
  public_id text unique not null,
  platform text not null,
  mode text not null default 'none',

  minimum_version_name text,
  minimum_build_number integer,
  recommended_version_name text,
  recommended_build_number integer,

  target_release_id uuid references public.app_releases(id) on delete restrict,

  title text not null,
  message text not null,

  effective_at timestamptz,
  expires_at timestamptz,
  grace_until timestamptz,
  -- 「実際にストアで取得できることを人が確認した」記録。
  store_availability_confirmed boolean not null default false,
  store_availability_confirmed_at timestamptz,

  status text not null default 'draft',
  -- Grace 0 を許すのは owner 承認付きの固定理由だけ。
  zero_grace_reason_code text,

  requested_by uuid references auth.users(id) on delete set null,
  approved_by uuid references auth.users(id) on delete set null,
  activated_by uuid references auth.users(id) on delete set null,
  cancelled_by uuid references auth.users(id) on delete set null,

  current_version integer not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  constraint app_update_policies_public_id_format
    check (public_id ~ '^UPD-[0-9]{8}-[0-9A-Z]{6}$'),
  constraint app_update_policies_platform_check
    check (platform in ('android', 'ios')),
  constraint app_update_policies_mode_check
    check (mode in ('none', 'recommended', 'required')),
  constraint app_update_policies_status_check
    check (status in ('draft', 'pending_approval', 'approved', 'scheduled',
                      'active', 'cancelled', 'superseded', 'expired')),
  constraint app_update_policies_min_build_range
    check (minimum_build_number is null
           or (minimum_build_number >= 1
               and minimum_build_number <= 2147483647)),
  constraint app_update_policies_rec_build_range
    check (recommended_build_number is null
           or (recommended_build_number >= 1
               and recommended_build_number <= 2147483647)),
  constraint app_update_policies_title_len
    check (length(title) between 1 and 60),
  constraint app_update_policies_message_len
    check (length(message) between 1 and 400),
  constraint app_update_policies_window
    check (expires_at is null or effective_at is null
           or expires_at > effective_at),
  constraint app_update_policies_grace_after_effective
    check (grace_until is null or effective_at is null
           or grace_until >= effective_at),
  constraint app_update_policies_zero_grace_reason_check
    check (zero_grace_reason_code is null
           or zero_grace_reason_code in ('critical_security',
                                         'data_corruption',
                                         'authentication_failure',
                                         'store_policy')),
  -- **required の必須条件を DB で固定する。**
  constraint app_update_policies_required_requirements
    check (
      mode <> 'required'
      or (minimum_build_number is not null
          and target_release_id is not null
          and effective_at is not null
          and grace_until is not null)
    ),
  -- recommended は推奨 Build を要求する。
  constraint app_update_policies_recommended_requirements
    check (mode <> 'recommended' or recommended_build_number is not null)
);

create index if not exists app_update_policies_platform_idx
  on public.app_update_policies(platform, status, effective_at desc);

drop trigger if exists set_app_update_policies_updated_at
  on public.app_update_policies;
create trigger set_app_update_policies_updated_at
  before update on public.app_update_policies
  for each row execute function public.set_updated_at();

-- release_approvals.policy_id は後から FK を張る（循環回避）。
do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'release_approvals_policy_fk'
  ) then
    alter table public.release_approvals
      add constraint release_approvals_policy_fk
      foreign key (policy_id) references public.app_update_policies(id)
      on delete cascade;
  end if;
end;
$$;

-- ------------------------------------------------------------
-- 9. app_update_policy_versions（追記専用）
-- ------------------------------------------------------------
create table if not exists public.app_update_policy_versions (
  id uuid primary key default gen_random_uuid(),
  policy_id uuid not null
    references public.app_update_policies(id) on delete cascade,
  version integer not null,
  snapshot jsonb not null,
  change_reason text,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),

  unique (policy_id, version),
  constraint app_update_policy_versions_reason_len
    check (change_reason is null or length(change_reason) <= 300)
);

create index if not exists app_update_policy_versions_policy_idx
  on public.app_update_policy_versions(policy_id, version desc);

-- ------------------------------------------------------------
-- 10. public_release_snapshots
--
-- **公開しない**: Internal Summary / Checklist / Admin ID /
-- Approval 履歴 / Commit / Branch / Build 内部 Reference /
-- Store Reference / Secret / Store URL。
-- ------------------------------------------------------------
create table if not exists public.public_release_snapshots (
  id uuid primary key default gen_random_uuid(),
  snapshot_version bigint unique not null,
  payload jsonb not null,
  checksum text not null,
  release_count integer not null default 0,
  required_policy_count integer not null default 0,
  created_at timestamptz not null default now(),

  -- 1MB 上限（指示書 §10）。
  constraint public_release_snapshots_size
    check (pg_column_size(payload) <= 1048576)
);

create index if not exists public_release_snapshots_latest_idx
  on public.public_release_snapshots(snapshot_version desc);

create sequence if not exists public.release_snapshot_version_seq
  as bigint start 1;

-- ------------------------------------------------------------
-- 11. RLS
--
-- SELECT だけポリシーを作る。INSERT / UPDATE / DELETE は作らない。
-- 書き込みはすべて security definer RPC 経由。
-- ------------------------------------------------------------
alter table public.app_releases enable row level security;
alter table public.app_release_versions enable row level security;
alter table public.release_checklist_templates enable row level security;
alter table public.release_checklist_items enable row level security;
alter table public.release_approvals enable row level security;
alter table public.app_update_policies enable row level security;
alter table public.app_update_policy_versions enable row level security;
alter table public.public_release_snapshots enable row level security;

drop policy if exists "app_releases_select_ops" on public.app_releases;
create policy "app_releases_select_ops" on public.app_releases
  for select using (public.has_admin_permission('release.read'));

drop policy if exists "app_release_versions_select_ops"
  on public.app_release_versions;
create policy "app_release_versions_select_ops" on public.app_release_versions
  for select using (public.has_admin_permission('release.read'));

drop policy if exists "release_checklist_templates_select_ops"
  on public.release_checklist_templates;
create policy "release_checklist_templates_select_ops"
  on public.release_checklist_templates
  for select using (public.has_admin_permission('release.read'));

drop policy if exists "release_checklist_items_select_ops"
  on public.release_checklist_items;
create policy "release_checklist_items_select_ops"
  on public.release_checklist_items
  for select using (public.has_admin_permission('release.read'));

drop policy if exists "release_approvals_select_ops" on public.release_approvals;
create policy "release_approvals_select_ops" on public.release_approvals
  for select using (public.has_admin_permission('release.read'));

drop policy if exists "app_update_policies_select_ops"
  on public.app_update_policies;
create policy "app_update_policies_select_ops" on public.app_update_policies
  for select using (public.has_admin_permission('release.read'));

drop policy if exists "app_update_policy_versions_select_ops"
  on public.app_update_policy_versions;
create policy "app_update_policy_versions_select_ops"
  on public.app_update_policy_versions
  for select using (public.has_admin_permission('release.read'));

drop policy if exists "public_release_snapshots_select_ops"
  on public.public_release_snapshots;
create policy "public_release_snapshots_select_ops"
  on public.public_release_snapshots
  for select using (public.has_admin_permission('release.read'));

revoke all on table public.app_releases from public, anon, authenticated;
revoke all on table public.app_release_versions
  from public, anon, authenticated;
revoke all on table public.release_checklist_templates
  from public, anon, authenticated;
revoke all on table public.release_checklist_items
  from public, anon, authenticated;
revoke all on table public.release_approvals from public, anon, authenticated;
revoke all on table public.app_update_policies
  from public, anon, authenticated;
revoke all on table public.app_update_policy_versions
  from public, anon, authenticated;
revoke all on table public.public_release_snapshots
  from public, anon, authenticated;

grant select on table public.app_releases to authenticated;
grant select on table public.app_release_versions to authenticated;
grant select on table public.release_checklist_templates to authenticated;
grant select on table public.release_checklist_items to authenticated;
grant select on table public.release_approvals to authenticated;
grant select on table public.app_update_policies to authenticated;
grant select on table public.app_update_policy_versions to authenticated;
grant select on table public.public_release_snapshots to authenticated;

grant select, insert, update on table public.app_releases to service_role;
grant select, insert on table public.app_release_versions to service_role;
grant select, insert, update on table public.release_checklist_templates
  to service_role;
grant select, insert, update on table public.release_checklist_items
  to service_role;
grant select, insert, update on table public.release_approvals to service_role;
grant select, insert, update on table public.app_update_policies
  to service_role;
grant select, insert on table public.app_update_policy_versions to service_role;
grant select, insert on table public.public_release_snapshots to service_role;
grant usage, select on sequence public.release_snapshot_version_seq
  to service_role;

-- ------------------------------------------------------------
-- 12. Checklist テンプレートの初期投入（指示書 §5）
--
-- **実行していない確認を passed にしない。** すべて pending で作られる。
-- ------------------------------------------------------------
insert into public.release_checklist_templates (
  template_key, category, title, description, evidence_kind, is_required,
  applies_to_platform, sort_order
) values
  -- Code
  ('code_commit_fixed', 'code', '対象 Commit を確定した',
   'Release に含める Commit SHA を記録する。', 'text', true, null, 10),
  ('code_worktree_clean', 'code', 'Working Tree が clean である',
   '未コミットの変更が無いことを確認する。', 'checkbox', true, null, 20),
  ('code_version_name', 'code', 'Version Name を更新した',
   'pubspec.yaml の version 左辺を更新する。', 'checkbox', true, null, 30),
  ('code_build_number', 'code', 'Build Number を更新した',
   'pubspec.yaml の version 右辺（+N）を更新する。', 'checkbox', true, null, 40),
  ('code_analyze', 'code', 'flutter analyze が成功した',
   null, 'checkbox', true, null, 50),
  ('code_tests', 'code', '自動テストが成功した',
   'flutter test / npm test の結果を確認する。', 'checkbox', true, null, 60),
  ('code_release_build', 'code', 'Release Build が成功した',
   null, 'checkbox', true, null, 70),

  -- Database / Edge
  ('db_migration_list', 'database', '適用する migration 一覧を確定した',
   null, 'text', true, null, 10),
  ('db_staging_applied', 'database', 'Staging へ適用した',
   null, 'checkbox', true, null, 20),
  ('db_production_applied', 'database', 'Production へ適用した',
   null, 'checkbox', true, null, 30),
  ('db_rls_verified', 'database', 'RLS を確認した',
   '新規テーブルの RLS 有効化とポリシーを確認する。', 'checkbox', true, null, 40),
  ('edge_deploy_targets', 'edge_functions', 'Deploy 対象の Edge Function を確定した',
   null, 'text', true, null, 10),
  ('edge_verify_jwt', 'edge_functions', 'Verify JWT の設定を確認した',
   '公開 Function は OFF、それ以外は ON であることを確認する。',
   'checkbox', true, null, 20),
  ('edge_smoke_test', 'edge_functions', 'Edge Function の Smoke Test を実施した',
   null, 'checkbox', true, null, 30),
  ('edge_rollback_plan', 'rollback', 'Edge / DB の Rollback 手順を確認した',
   null, 'checkbox', true, null, 10),
  ('secrets_configured', 'secrets', '必要な Secret を設定した',
   '**値そのものはここへ書かない。** 設定済みかどうかだけ記録する。',
   'checkbox', true, null, 10),

  -- AI（OPS-6 の安全な Deploy 順序・指示書 §1）
  ('ai_migration_0036', 'ai', '1. migration 0036 を適用した',
   null, 'checkbox', true, null, 10),
  ('ai_health_function_first', 'ai',
   '2. ai-provider-health だけを先行 Deploy した',
   'AI 実行 Function より先に Health を用意する。', 'checkbox', true, null, 20),
  ('ai_model_health_checked', 'ai',
   '3. 現在 Model の Metadata Health / Smoke Test を実施した',
   null, 'checkbox', true, null, 30),
  ('ai_model_promoted', 'ai',
   '4. 確認済み Model だけを active / selectable へ昇格した',
   '**未検証 Model を新規 Route へ切り替えない。**', 'checkbox', true, null, 40),
  ('ai_execution_functions_deployed', 'ai',
   '5. ai-outfit / ai-image-tagging / update-trend-dictionary を Deploy した',
   null, 'checkbox', true, null, 50),
  ('ai_runtime_config_verified', 'ai',
   '6. Runtime Config / Fallback / Kill Switch を Staging で確認した',
   null, 'checkbox', true, null, 60),
  ('ai_maintenance_function_deployed', 'ai',
   '7. maintain-ai-ops-data を Deploy した', null, 'checkbox', true, null, 70),
  ('ai_ops_cron_token', 'ai', '8. AI_OPS_CRON_TOKEN と Cron を設定した',
   '**値そのものはここへ書かない。**', 'checkbox', true, null, 80),

  -- Authentication
  ('auth_email_otp', 'authentication', 'メール OTP ログインを確認した',
   null, 'checkbox', true, null, 10),
  ('auth_google', 'authentication', 'Google Sign-In を確認した',
   null, 'checkbox', true, null, 20),
  ('auth_apple', 'authentication', 'Apple Sign-In を確認した',
   null, 'checkbox', true, 'ios', 30),
  ('auth_session_restore', 'authentication', 'セッション復元を確認した',
   null, 'checkbox', true, null, 40),
  ('auth_consent', 'authentication', '規約同意フローを確認した',
   null, 'checkbox', true, null, 50),
  ('auth_account_delete', 'authentication', 'アカウント削除を確認した',
   null, 'checkbox', true, null, 60),

  -- Billing / Ads / Push
  ('billing_revenuecat_config', 'billing',
   'RevenueCat の Offering / Entitlement / Webhook を確認した',
   null, 'checkbox', true, null, 10),
  ('billing_sandbox', 'billing',
   'Sandbox 購入 / 復元 / 期限切れ / plan 反映を確認した',
   null, 'checkbox', true, null, 20),
  ('ads_ump_att', 'ads', 'UMP / ATT の表示を確認した',
   null, 'checkbox', true, null, 10),
  ('ads_reward_ssv', 'ads', 'リワード広告の SSV を確認した',
   null, 'checkbox', true, null, 20),
  ('ads_premium_hidden', 'ads', 'Premium で広告が非表示になることを確認した',
   null, 'checkbox', true, null, 30),
  ('push_delivery', 'push',
   'FCM / APNs の Foreground / Background / Cold Start を確認した',
   null, 'checkbox', true, null, 10),
  ('push_types', 'push', 'support_reply / admin_broadcast の受信を確認した',
   null, 'checkbox', true, null, 20),

  -- Legal / Privacy
  ('legal_terms', 'legal', '利用規約を確認した', null, 'checkbox', true, null, 10),
  ('legal_privacy', 'privacy', 'プライバシーポリシーを確認した',
   null, 'checkbox', true, null, 10),
  ('legal_tokushoho', 'legal', '特定商取引法に基づく表記を確認した',
   null, 'checkbox', true, null, 20),
  ('legal_contact', 'legal', '問い合わせ先を確認した', null, 'checkbox', true, null, 30),

  -- QA
  ('qa_android_e2e', 'qa', 'Android の E2E を実施した',
   null, 'checkbox', true, 'android', 10),
  ('qa_ios_e2e', 'qa', 'iOS の E2E を実施した', null, 'checkbox', true, 'ios', 20),
  ('qa_camera_photo', 'qa', 'カメラ / 写真選択 / EXIF 除去を確認した',
   null, 'checkbox', true, null, 30),
  ('qa_support_features', 'qa',
   'FAQ / 問い合わせ / サービス状況 / AI を確認した', null, 'checkbox', true, null, 40),

  -- Store
  ('store_listing', 'store', 'ストア説明文・画像を確認した',
   null, 'checkbox', true, null, 10),
  ('store_age_rating', 'store', '年齢区分を確認した', null, 'checkbox', true, null, 20),
  ('store_review_note', 'store', '審査メモを用意した', null, 'checkbox', true, null, 30),

  -- Monitoring / Rollback / Operations
  ('monitoring_incident_owner', 'monitoring', 'Incident の担当を決めた',
   null, 'checkbox', true, null, 10),
  ('monitoring_notification_stop', 'monitoring', '通知停止の手順を確認した',
   null, 'checkbox', true, null, 20),
  ('monitoring_ai_kill_switch', 'monitoring', 'AI 停止の手順を確認した',
   null, 'checkbox', true, null, 30),
  ('rollback_previous_version', 'rollback', '旧 Version へ戻す手順を確認した',
   null, 'checkbox', true, null, 20),
  ('rollback_stop_distribution', 'rollback', '配信停止の手順を確認した',
   null, 'checkbox', true, null, 30),
  ('operations_release_notes', 'operations', '公開 Release Notes を用意した',
   'HTML・画像・外部 URL は入れない。', 'checkbox', true, null, 10)
on conflict (template_key) do nothing;

-- ------------------------------------------------------------
-- 13. Release のヘルパー
-- ------------------------------------------------------------

-- 行を取得して Optimistic Lock を検証する。
create or replace function public.release_fetch_locked(
  p_release_id uuid,
  p_expected_version integer
) returns public.app_releases
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.app_releases%rowtype;
begin
  select * into v_row from public.app_releases
  where id = p_release_id for update;
  if not found then
    raise exception 'OPS_RELEASE_NOT_FOUND' using errcode = 'P0002';
  end if;
  if p_expected_version is null
     or v_row.current_version is distinct from p_expected_version then
    raise exception 'OPS_RELEASE_VERSION_CONFLICT' using errcode = '40001';
  end if;
  return v_row;
end;
$$;

revoke all on function public.release_fetch_locked(uuid, integer)
  from public, anon, authenticated;
grant execute on function public.release_fetch_locked(uuid, integer)
  to service_role;

-- 状態遷移表（DB で固定する・指示書 §6）。
create or replace function public.release_transition_allowed(
  p_from text,
  p_to text
) returns boolean
language sql
immutable
set search_path = public
as $$
  select case p_from
    when 'draft' then p_to in ('qa', 'cancelled')
    when 'qa' then p_to in ('ready_for_approval', 'draft', 'cancelled')
    when 'ready_for_approval' then p_to in ('approved', 'qa', 'cancelled')
    when 'approved' then p_to in ('submitted', 'cancelled')
    when 'submitted' then p_to in ('in_review', 'rejected', 'cancelled')
    when 'in_review' then p_to in ('store_approved', 'rejected')
    when 'store_approved' then p_to in ('rolling_out', 'halted')
    when 'rolling_out' then p_to in ('live', 'halted')
    when 'live' then p_to in ('halted', 'superseded')
    when 'halted' then p_to in ('rolling_out', 'cancelled', 'superseded')
    when 'rejected' then p_to in ('draft', 'cancelled')
    else false
  end;
$$;

revoke all on function public.release_transition_allowed(text, text)
  from public, anon;
grant execute on function public.release_transition_allowed(text, text)
  to authenticated;
grant execute on function public.release_transition_allowed(text, text)
  to service_role;

-- Checklist の集計（必須の未完了 / failed / waived を数える）。
create or replace function public.release_checklist_state(p_release_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'total', count(*)::integer,
    'required', count(*) filter (where is_required)::integer,
    'passed', count(*) filter (where status = 'passed')::integer,
    'failed', count(*) filter (where status = 'failed')::integer,
    'waived', count(*) filter (where status = 'waived')::integer,
    'notApplicable',
      count(*) filter (where status = 'not_applicable')::integer,
    'requiredPending', count(*) filter (
      where is_required and status = 'pending')::integer,
    'requiredFailed', count(*) filter (
      where is_required and status = 'failed')::integer,
    'requiredWaived', count(*) filter (
      where is_required and status = 'waived')::integer
  )
  from public.release_checklist_items
  where release_id = p_release_id;
$$;

revoke all on function public.release_checklist_state(uuid)
  from public, anon;
grant execute on function public.release_checklist_state(uuid)
  to authenticated;
grant execute on function public.release_checklist_state(uuid)
  to service_role;

-- 編集履歴を追記する（過去 Version を上書きしない）。
create or replace function public.release_record_version(
  p_release_id uuid,
  p_version integer,
  p_reason text
) returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.app_releases%rowtype;
begin
  select * into v_row from public.app_releases where id = p_release_id;

  insert into public.app_release_versions (
    release_id, version, snapshot, change_reason, created_by
  ) values (
    p_release_id, p_version,
    jsonb_build_object(
      'platform', v_row.platform,
      'versionName', v_row.version_name,
      'buildNumber', v_row.build_number,
      'channel', v_row.channel,
      'status', v_row.status,
      'releaseTitle', v_row.release_title,
      'storeAvailableAt', v_row.store_available_at),
    left(p_reason, 300), auth.uid()
  )
  on conflict (release_id, version) do nothing;
end;
$$;

revoke all on function public.release_record_version(uuid, integer, text)
  from public, anon, authenticated;
grant execute on function public.release_record_version(uuid, integer, text)
  to service_role;

-- ------------------------------------------------------------
-- 14. Ops 参照 RPC
-- ------------------------------------------------------------
create or replace function public.get_ops_release_summary()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case when public.has_admin_permission('release.read') then
    jsonb_build_object(
      'draftCount', (select count(*)::integer from public.app_releases
                     where status = 'draft'),
      'qaCount', (select count(*)::integer from public.app_releases
                  where status = 'qa'),
      'awaitingApprovalCount', (select count(*)::integer
                                from public.app_releases
                                where status = 'ready_for_approval'),
      'inReviewCount', (select count(*)::integer from public.app_releases
                        where status in ('submitted', 'in_review')),
      'rollingOutCount', (select count(*)::integer from public.app_releases
                          where status = 'rolling_out'),
      'liveCount', (select count(*)::integer from public.app_releases
                    where status = 'live'),
      'haltedCount', (select count(*)::integer from public.app_releases
                      where status = 'halted'),
      'checklistIncompleteCount', (
        select count(*)::integer from public.app_releases r
        where r.status in ('draft', 'qa', 'ready_for_approval')
          and exists (
            select 1 from public.release_checklist_items i
            where i.release_id = r.id and i.is_required
              and i.status in ('pending', 'failed')
          )),
      'storeUnconfirmedCount', (
        select count(*)::integer from public.app_releases
        where status in ('store_approved', 'rolling_out', 'live')
          and store_available_at is null),
      'activePolicyCount', (select count(*)::integer
                            from public.app_update_policies
                            where status = 'active'),
      'requiredPolicyCount', (select count(*)::integer
                              from public.app_update_policies
                              where status = 'active' and mode = 'required'),
      'latestAndroid', (
        select jsonb_build_object(
          'publicId', public_id, 'versionName', version_name,
          'buildNumber', build_number, 'status', status)
        from public.app_releases
        where platform = 'android' and channel = 'production'
        order by build_number desc limit 1),
      'latestIos', (
        select jsonb_build_object(
          'publicId', public_id, 'versionName', version_name,
          'buildNumber', build_number, 'status', status)
        from public.app_releases
        where platform = 'ios' and channel = 'production'
        order by build_number desc limit 1),
      'generatedAt', to_char(now() at time zone 'utc',
                             'YYYY-MM-DD"T"HH24:MI:SS"Z"')
    )
  else null end;
$$;

revoke all on function public.get_ops_release_summary() from public, anon;
grant execute on function public.get_ops_release_summary() to authenticated;
grant execute on function public.get_ops_release_summary() to service_role;

create or replace function public.get_ops_releases(
  p_platform text,
  p_status text,
  p_channel text,
  p_limit integer,
  p_offset integer
) returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case when public.has_admin_permission('release.read') then
    coalesce(jsonb_agg(row_to_json(t) order by t."buildNumber" desc),
             '[]'::jsonb)
  else null end
  from (
    select r.id,
           r.public_id as "publicId",
           r.platform,
           r.version_name as "versionName",
           r.build_number as "buildNumber",
           r.channel,
           r.status,
           r.release_title as "releaseTitle",
           r.current_version as "version",
           to_char(r.store_available_at at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "storeAvailableAt",
           to_char(r.updated_at at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "updatedAt",
           public.release_checklist_state(r.id) as checklist
    from public.app_releases r
    where (p_platform is null or r.platform = p_platform)
      and (p_status is null or r.status = p_status)
      and (p_channel is null or r.channel = p_channel)
    order by r.build_number desc, r.created_at desc
    limit greatest(1, least(coalesce(p_limit, 25), 100))
    offset greatest(0, coalesce(p_offset, 0))
  ) t;
$$;

revoke all on function public.get_ops_releases(text, text, text, integer, integer)
  from public, anon;
grant execute on function public.get_ops_releases(
  text, text, text, integer, integer) to authenticated;
grant execute on function public.get_ops_releases(
  text, text, text, integer, integer) to service_role;

create or replace function public.get_ops_release(p_release_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_row public.app_releases%rowtype;
begin
  perform public.release_require('release.read');

  select * into v_row from public.app_releases where id = p_release_id;
  if not found then
    raise exception 'OPS_RELEASE_NOT_FOUND' using errcode = 'P0002';
  end if;

  return jsonb_build_object(
    'id', v_row.id,
    'publicId', v_row.public_id,
    'platform', v_row.platform,
    'versionName', v_row.version_name,
    'buildNumber', v_row.build_number,
    'channel', v_row.channel,
    'status', v_row.status,
    'releaseTitle', v_row.release_title,
    'internalSummary', v_row.internal_summary,
    'publicReleaseNotes', v_row.public_release_notes,
    'sourceCommitSha', v_row.source_commit_sha,
    'sourceBranch', v_row.source_branch,
    'buildProvider', v_row.build_provider,
    'buildReference', v_row.build_reference,
    'storeSubmissionReferenceMasked', v_row.store_submission_reference_masked,
    'plannedAt', to_char(v_row.planned_at at time zone 'utc',
                         'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'submittedAt', to_char(v_row.submitted_at at time zone 'utc',
                           'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'approvedAt', to_char(v_row.approved_at at time zone 'utc',
                          'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'storeAvailableAt', to_char(v_row.store_available_at at time zone 'utc',
                                'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'rolloutStartedAt', to_char(v_row.rollout_started_at at time zone 'utc',
                                'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'rolloutCompletedAt', to_char(v_row.rollout_completed_at at time zone 'utc',
                                  'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'haltedAt', to_char(v_row.halted_at at time zone 'utc',
                        'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'supersededAt', to_char(v_row.superseded_at at time zone 'utc',
                            'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'version', v_row.current_version,
    'isOwnRelease', v_row.created_by = auth.uid(),
    'storeConfirmed', v_row.store_available_at is not null,
    'checklist', public.release_checklist_state(v_row.id),
    'approvals', coalesce((
      select jsonb_agg(jsonb_build_object(
        'approvalType', a.approval_type,
        'status', a.status,
        'requestNote', a.request_note,
        'reviewNote', a.review_note,
        'isOwnRequest', a.requested_by = auth.uid(),
        'requestedAt', to_char(a.requested_at at time zone 'utc',
                               'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
        'reviewedAt', to_char(a.reviewed_at at time zone 'utc',
                              'YYYY-MM-DD"T"HH24:MI:SS"Z"')
      ) order by a.requested_at desc)
      from public.release_approvals a where a.release_id = p_release_id
    ), '[]'::jsonb),
    'versions', coalesce((
      select jsonb_agg(jsonb_build_object(
        'version', v.version,
        'snapshot', v.snapshot,
        'changeReason', v.change_reason,
        'createdAt', to_char(v.created_at at time zone 'utc',
                             'YYYY-MM-DD"T"HH24:MI:SS"Z"')
      ) order by v.version desc)
      from (
        select * from public.app_release_versions
        where release_id = p_release_id
        order by version desc limit 20
      ) v
    ), '[]'::jsonb)
  );
end;
$$;

revoke all on function public.get_ops_release(uuid) from public, anon;
grant execute on function public.get_ops_release(uuid) to authenticated;
grant execute on function public.get_ops_release(uuid) to service_role;

create or replace function public.get_ops_release_checklist(p_release_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case when public.has_admin_permission('release.read') then
    coalesce(jsonb_agg(row_to_json(t)
                       order by t.category, t."sortOrder"), '[]'::jsonb)
  else null end
  from (
    select i.id,
           i.template_key as "templateKey",
           i.category,
           i.title,
           i.evidence_kind as "evidenceKind",
           i.is_required as "isRequired",
           i.sort_order as "sortOrder",
           i.status,
           i.evidence_note as "evidenceNote",
           i.evidence_reference_masked as "evidenceReferenceMasked",
           to_char(i.evidence_at at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "evidenceAt",
           i.waiver_reason as "waiverReason",
           to_char(i.updated_at at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "updatedAt"
    from public.release_checklist_items i
    where i.release_id = p_release_id
  ) t;
$$;

revoke all on function public.get_ops_release_checklist(uuid)
  from public, anon;
grant execute on function public.get_ops_release_checklist(uuid)
  to authenticated;
grant execute on function public.get_ops_release_checklist(uuid)
  to service_role;

-- ------------------------------------------------------------
-- 15. Release の書き込み RPC
-- ------------------------------------------------------------
create or replace function public.create_ops_release(
  p_platform text,
  p_version_name text,
  p_build_number integer,
  p_channel text,
  p_release_title text,
  p_internal_summary text,
  p_public_release_notes text,
  p_source_commit_sha text,
  p_source_branch text,
  p_build_provider text,
  p_planned_at timestamptz
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
  v_public_id text;
begin
  perform public.release_require('release.write');

  if p_platform not in ('android', 'ios') then
    raise exception 'OPS_RELEASE_INVALID_PLATFORM_CHANNEL' using errcode = '22023';
  end if;
  if p_channel not in ('internal', 'closed_test', 'testflight', 'production') then
    raise exception 'OPS_RELEASE_INVALID_PLATFORM_CHANNEL' using errcode = '22023';
  end if;
  -- Android の TestFlight / iOS の Closed Test を拒否する。
  if (p_platform = 'android' and p_channel = 'testflight')
     or (p_platform = 'ios' and p_channel = 'closed_test') then
    raise exception 'OPS_RELEASE_INVALID_PLATFORM_CHANNEL' using errcode = '22023';
  end if;

  perform public.release_assert_safe_text(p_public_release_notes);
  perform public.assert_no_sensitive_text('release_title', p_release_title);
  perform public.assert_no_sensitive_text('internal_summary', p_internal_summary);
  perform public.assert_no_sensitive_text('public_release_notes',
                                          p_public_release_notes);

  if exists (
    select 1 from public.app_releases
    where platform = p_platform and channel = p_channel
      and build_number = p_build_number
  ) then
    raise exception 'OPS_RELEASE_DUPLICATE_BUILD' using errcode = '23505';
  end if;

  v_public_id := public.generate_release_public_id('REL');

  insert into public.app_releases (
    public_id, platform, version_name, build_number, channel, status,
    release_title, internal_summary, public_release_notes,
    source_commit_sha, source_branch, build_provider, planned_at, created_by
  ) values (
    v_public_id, p_platform, p_version_name, p_build_number, p_channel, 'draft',
    left(p_release_title, 120), left(p_internal_summary, 2000),
    left(p_public_release_notes, 2000),
    lower(nullif(p_source_commit_sha, '')), nullif(p_source_branch, ''),
    nullif(p_build_provider, ''), p_planned_at, auth.uid()
  ) returning id into v_id;

  -- Checklist を Template から展開する（すべて pending）。
  insert into public.release_checklist_items (
    release_id, template_key, category, title, evidence_kind, is_required,
    sort_order, status
  )
  select v_id, t.template_key, t.category, t.title, t.evidence_kind,
         t.is_required, t.sort_order, 'pending'
  from public.release_checklist_templates t
  where t.is_active
    and (t.applies_to_platform is null or t.applies_to_platform = p_platform)
  on conflict (release_id, template_key) do nothing;

  perform public.release_record_version(v_id, 1, 'created');

  perform public.log_admin_audit(
    'release.created', 'success', 'app_releases', v_public_id, null, null,
    jsonb_build_object('platform', p_platform, 'versionName', p_version_name,
                       'buildNumber', p_build_number, 'channel', p_channel),
    null, null);

  return jsonb_build_object('id', v_id, 'publicId', v_public_id, 'version', 1);
end;
$$;

revoke all on function public.create_ops_release(
  text, text, integer, text, text, text, text, text, text, text, timestamptz)
  from public, anon;
grant execute on function public.create_ops_release(
  text, text, integer, text, text, text, text, text, text, text, timestamptz)
  to authenticated;
grant execute on function public.create_ops_release(
  text, text, integer, text, text, text, text, text, text, text, timestamptz)
  to service_role;

create or replace function public.update_ops_release(
  p_release_id uuid,
  p_release_title text,
  p_internal_summary text,
  p_public_release_notes text,
  p_source_commit_sha text,
  p_source_branch text,
  p_build_provider text,
  p_build_reference text,
  p_store_submission_reference_masked text,
  p_planned_at timestamptz,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.app_releases%rowtype;
  v_version integer;
begin
  perform public.release_require('release.write');

  perform public.release_assert_safe_text(p_public_release_notes);
  perform public.assert_no_sensitive_text('release_title', p_release_title);
  perform public.assert_no_sensitive_text('internal_summary', p_internal_summary);
  perform public.assert_no_sensitive_text('public_release_notes',
                                          p_public_release_notes);

  v_row := public.release_fetch_locked(p_release_id, p_expected_version);

  -- 公開済みの Release の内容は編集させない（履歴の意味を守る）。
  if v_row.status in ('live', 'superseded', 'cancelled') then
    raise exception 'OPS_RELEASE_INVALID_TRANSITION' using errcode = '22023';
  end if;

  update public.app_releases
  set release_title = left(coalesce(p_release_title, release_title), 120),
      internal_summary = left(p_internal_summary, 2000),
      public_release_notes = left(p_public_release_notes, 2000),
      source_commit_sha = lower(nullif(p_source_commit_sha, '')),
      source_branch = nullif(p_source_branch, ''),
      build_provider = nullif(p_build_provider, ''),
      build_reference = nullif(p_build_reference, ''),
      store_submission_reference_masked =
        nullif(p_store_submission_reference_masked, ''),
      planned_at = p_planned_at,
      current_version = current_version + 1
  where id = p_release_id
  returning current_version into v_version;

  perform public.release_record_version(p_release_id, v_version, 'updated');

  perform public.log_admin_audit(
    'release.updated', 'success', 'app_releases', v_row.public_id, null,
    jsonb_build_object('version', v_row.current_version),
    jsonb_build_object('version', v_version),
    null, null);

  return jsonb_build_object('version', v_version);
end;
$$;

revoke all on function public.update_ops_release(
  uuid, text, text, text, text, text, text, text, text, timestamptz, integer)
  from public, anon;
grant execute on function public.update_ops_release(
  uuid, text, text, text, text, text, text, text, text, timestamptz, integer)
  to authenticated;
grant execute on function public.update_ops_release(
  uuid, text, text, text, text, text, text, text, text, timestamptz, integer)
  to service_role;

-- Checklist 1 件の更新。**waived の必須項目は owner だけ。**
create or replace function public.set_ops_release_checklist_item(
  p_release_id uuid,
  p_template_key text,
  p_status text,
  p_evidence_note text,
  p_evidence_reference_masked text,
  p_waiver_reason text,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.app_releases%rowtype;
  v_item public.release_checklist_items%rowtype;
  v_role text;
  v_version integer;
begin
  perform public.release_require('release.write');

  if p_status not in ('pending', 'passed', 'failed', 'not_applicable',
                      'waived') then
    raise exception 'OPS_RELEASE_UNEXPECTED' using errcode = '22023';
  end if;

  perform public.assert_no_sensitive_text('evidence_note', p_evidence_note);
  perform public.release_assert_safe_text(p_evidence_note);
  perform public.assert_no_sensitive_text('waiver_reason', p_waiver_reason);
  perform public.release_assert_safe_text(p_waiver_reason);

  v_row := public.release_fetch_locked(p_release_id, p_expected_version);

  select * into v_item from public.release_checklist_items
  where release_id = p_release_id and template_key = p_template_key
  for update;
  if not found then
    raise exception 'OPS_RELEASE_NOT_FOUND' using errcode = 'P0002';
  end if;

  -- **必須項目の waived は owner だけ。** 理由も必須。
  if p_status = 'waived' and v_item.is_required then
    select role into v_role from public.admin_users where user_id = auth.uid();
    if v_role is distinct from 'owner' then
      raise exception 'OPS_RELEASE_FORBIDDEN' using errcode = '42501';
    end if;
    if p_waiver_reason is null or length(trim(p_waiver_reason)) = 0 then
      raise exception 'OPS_RELEASE_UNEXPECTED' using errcode = '22023';
    end if;
  end if;

  update public.release_checklist_items
  set status = p_status,
      evidence_note = left(p_evidence_note, 300),
      evidence_reference_masked = nullif(p_evidence_reference_masked, ''),
      evidence_at = case when p_status = 'passed' then now() else null end,
      waiver_reason = case when p_status = 'waived'
                           then left(p_waiver_reason, 300) else null end,
      updated_by = auth.uid()
  where id = v_item.id;

  update public.app_releases
  set current_version = current_version + 1
  where id = p_release_id
  returning current_version into v_version;

  perform public.log_admin_audit(
    case when p_status = 'waived' then 'release.checklist_waived'
         else 'release.checklist_updated' end,
    'success', 'release_checklist_items',
    v_row.public_id || '/' || p_template_key, null,
    jsonb_build_object('status', v_item.status),
    jsonb_build_object('status', p_status, 'isRequired', v_item.is_required),
    null, null);

  return jsonb_build_object('version', v_version,
                            'checklist',
                            public.release_checklist_state(p_release_id));
end;
$$;

revoke all on function public.set_ops_release_checklist_item(
  uuid, text, text, text, text, text, integer) from public, anon;
grant execute on function public.set_ops_release_checklist_item(
  uuid, text, text, text, text, text, integer) to authenticated;
grant execute on function public.set_ops_release_checklist_item(
  uuid, text, text, text, text, text, integer) to service_role;

-- 承認申請。
create or replace function public.request_ops_release_approval(
  p_release_id uuid,
  p_request_note text,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.app_releases%rowtype;
  v_state jsonb;
  v_version integer;
begin
  perform public.release_require('release.write');
  perform public.assert_no_sensitive_text('request_note', p_request_note);

  v_row := public.release_fetch_locked(p_release_id, p_expected_version);

  if not public.release_transition_allowed(v_row.status, 'ready_for_approval')
     and v_row.status <> 'ready_for_approval' then
    raise exception 'OPS_RELEASE_INVALID_TRANSITION' using errcode = '22023';
  end if;

  -- **必須 Checklist が完了していないと申請できない。**
  -- failed が 1 件でもあれば不可。
  v_state := public.release_checklist_state(p_release_id);
  if (v_state ->> 'requiredPending')::integer > 0
     or (v_state ->> 'requiredFailed')::integer > 0
     or (v_state ->> 'failed')::integer > 0 then
    raise exception 'OPS_RELEASE_CHECKLIST_INCOMPLETE' using errcode = '22023';
  end if;

  insert into public.release_approvals (
    approval_type, release_id, status, requested_by, request_note
  ) values (
    'release', p_release_id, 'pending', auth.uid(), left(p_request_note, 300)
  );

  update public.app_releases
  set status = 'ready_for_approval',
      current_version = current_version + 1
  where id = p_release_id
  returning current_version into v_version;

  perform public.release_record_version(p_release_id, v_version,
                                        'approval_requested');
  perform public.log_admin_audit(
    'release.approval_requested', 'success', 'app_releases', v_row.public_id,
    null, jsonb_build_object('status', v_row.status),
    jsonb_build_object('status', 'ready_for_approval'), null, null);

  return jsonb_build_object('version', v_version,
                            'status', 'ready_for_approval');
end;
$$;

revoke all on function public.request_ops_release_approval(uuid, text, integer)
  from public, anon;
grant execute on function public.request_ops_release_approval(
  uuid, text, integer) to authenticated;
grant execute on function public.request_ops_release_approval(
  uuid, text, integer) to service_role;

-- 承認。**作成者と申請者は承認できない。**
create or replace function public.approve_ops_release(
  p_release_id uuid,
  p_review_note text,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.app_releases%rowtype;
  v_approval public.release_approvals%rowtype;
  v_version integer;
begin
  perform public.release_require('release.approve');
  perform public.assert_no_sensitive_text('review_note', p_review_note);

  v_row := public.release_fetch_locked(p_release_id, p_expected_version);

  if v_row.status <> 'ready_for_approval' then
    raise exception 'OPS_RELEASE_INVALID_TRANSITION' using errcode = '22023';
  end if;

  -- **Release 作成者本人は承認できない。**
  if v_row.created_by = auth.uid() then
    raise exception 'OPS_RELEASE_SELF_APPROVAL_FORBIDDEN' using errcode = '42501';
  end if;

  select * into v_approval from public.release_approvals
  where release_id = p_release_id and approval_type = 'release'
    and status = 'pending'
  order by requested_at desc limit 1 for update;
  if not found then
    raise exception 'OPS_RELEASE_NOT_FOUND' using errcode = 'P0002';
  end if;

  -- **申請者本人も承認できない。**
  if v_approval.requested_by = auth.uid() then
    raise exception 'OPS_RELEASE_SELF_APPROVAL_FORBIDDEN' using errcode = '42501';
  end if;

  update public.release_approvals
  set status = 'approved', reviewed_by = auth.uid(), reviewed_at = now(),
      review_note = left(p_review_note, 300)
  where id = v_approval.id;

  update public.app_releases
  set status = 'approved', approved_by = auth.uid(), approved_at = now(),
      current_version = current_version + 1
  where id = p_release_id
  returning current_version into v_version;

  perform public.release_record_version(p_release_id, v_version, 'approved');
  perform public.log_admin_audit(
    'release.approved', 'success', 'app_releases', v_row.public_id, null,
    jsonb_build_object('status', v_row.status),
    jsonb_build_object('status', 'approved'), null, null);

  return jsonb_build_object('version', v_version, 'status', 'approved');
end;
$$;

revoke all on function public.approve_ops_release(uuid, text, integer)
  from public, anon;
grant execute on function public.approve_ops_release(uuid, text, integer)
  to authenticated;
grant execute on function public.approve_ops_release(uuid, text, integer)
  to service_role;

create or replace function public.reject_ops_release(
  p_release_id uuid,
  p_review_note text,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.app_releases%rowtype;
  v_approval public.release_approvals%rowtype;
  v_version integer;
begin
  perform public.release_require('release.approve');
  perform public.assert_no_sensitive_text('review_note', p_review_note);

  v_row := public.release_fetch_locked(p_release_id, p_expected_version);
  if v_row.status <> 'ready_for_approval' then
    raise exception 'OPS_RELEASE_INVALID_TRANSITION' using errcode = '22023';
  end if;
  if v_row.created_by = auth.uid() then
    raise exception 'OPS_RELEASE_SELF_APPROVAL_FORBIDDEN' using errcode = '42501';
  end if;

  select * into v_approval from public.release_approvals
  where release_id = p_release_id and approval_type = 'release'
    and status = 'pending'
  order by requested_at desc limit 1 for update;
  if found then
    if v_approval.requested_by = auth.uid() then
      raise exception 'OPS_RELEASE_SELF_APPROVAL_FORBIDDEN'
        using errcode = '42501';
    end if;
    update public.release_approvals
    set status = 'rejected', reviewed_by = auth.uid(), reviewed_at = now(),
        review_note = left(p_review_note, 300)
    where id = v_approval.id;
  end if;

  update public.app_releases
  set status = 'qa', current_version = current_version + 1
  where id = p_release_id
  returning current_version into v_version;

  perform public.release_record_version(p_release_id, v_version, 'rejected');
  perform public.log_admin_audit(
    'release.rejected', 'success', 'app_releases', v_row.public_id, null,
    jsonb_build_object('status', v_row.status),
    jsonb_build_object('status', 'qa'), null, null);

  return jsonb_build_object('version', v_version, 'status', 'qa');
end;
$$;

revoke all on function public.reject_ops_release(uuid, text, integer)
  from public, anon;
grant execute on function public.reject_ops_release(uuid, text, integer)
  to authenticated;
grant execute on function public.reject_ops_release(uuid, text, integer)
  to service_role;

-- 状態変更。**ストアへは何も送らない（人が確認して記録するだけ）。**
create or replace function public.change_ops_release_status(
  p_release_id uuid,
  p_next_status text,
  p_note text,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.app_releases%rowtype;
  v_version integer;
  v_resume_approval public.release_approvals%rowtype;
begin
  perform public.release_require('release.write');
  perform public.assert_no_sensitive_text('note', p_note);

  v_row := public.release_fetch_locked(p_release_id, p_expected_version);

  if not public.release_transition_allowed(v_row.status, p_next_status) then
    raise exception 'OPS_RELEASE_INVALID_TRANSITION' using errcode = '22023';
  end if;

  -- approved より先へ進めるには承認済みであることが必要。
  if p_next_status = 'submitted' and v_row.approved_by is null then
    raise exception 'OPS_RELEASE_INVALID_TRANSITION' using errcode = '22023';
  end if;

  -- **配信開始・公開はストア公開確認が済んでいることを要求する。**
  if p_next_status in ('rolling_out', 'live')
     and v_row.store_available_at is null then
    raise exception 'OPS_RELEASE_STORE_CONFIRMATION_REQUIRED'
      using errcode = '22023';
  end if;

  -- halted からの再開は別承認が必要。
  if v_row.status = 'halted' and p_next_status = 'rolling_out' then
    select * into v_resume_approval from public.release_approvals
    where release_id = p_release_id and approval_type = 'rollout_resume'
      and status = 'approved'
    order by reviewed_at desc limit 1;
    if not found then
      raise exception 'OPS_RELEASE_INVALID_TRANSITION' using errcode = '22023';
    end if;
  end if;

  update public.app_releases
  set status = p_next_status,
      submitted_at = case when p_next_status = 'submitted' then now()
                          else submitted_at end,
      rollout_started_at = case when p_next_status = 'rolling_out' then now()
                                else rollout_started_at end,
      rollout_completed_at = case when p_next_status = 'live' then now()
                                  else rollout_completed_at end,
      halted_at = case when p_next_status = 'halted' then now()
                       else halted_at end,
      superseded_at = case when p_next_status = 'superseded' then now()
                           else superseded_at end,
      current_version = current_version + 1
  where id = p_release_id
  returning current_version into v_version;

  perform public.release_record_version(p_release_id, v_version, p_next_status);
  perform public.log_admin_audit(
    case p_next_status
      when 'halted' then 'release.halted'
      when 'rolling_out' then
        case when v_row.status = 'halted' then 'release.resumed'
             else 'release.status_changed' end
      when 'superseded' then 'release.superseded'
      else 'release.status_changed' end,
    'success', 'app_releases', v_row.public_id, left(p_note, 300),
    jsonb_build_object('status', v_row.status),
    jsonb_build_object('status', p_next_status), null, null);

  return jsonb_build_object('version', v_version, 'status', p_next_status);
end;
$$;

revoke all on function public.change_ops_release_status(
  uuid, text, text, integer) from public, anon;
grant execute on function public.change_ops_release_status(
  uuid, text, text, integer) to authenticated;
grant execute on function public.change_ops_release_status(
  uuid, text, text, integer) to service_role;

-- ------------------------------------------------------------
-- 16. ストア公開確認（指示書 §8）
--
-- **この操作はストアへ公開しない。**
-- 実際のストアで対象 Version / Build を取得できることを確認した記録。
-- Store Credential / API Token / 任意 URL / 証明書は受け取らない。
-- ------------------------------------------------------------
create or replace function public.confirm_ops_release_store_availability(
  p_release_id uuid,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.app_releases%rowtype;
  v_version integer;
begin
  perform public.release_require('release.store.confirm');

  v_row := public.release_fetch_locked(p_release_id, p_expected_version);

  -- 審査通過前の Release を「ストアで取得できる」とは記録させない。
  if v_row.status not in ('store_approved', 'rolling_out', 'live') then
    raise exception 'OPS_RELEASE_INVALID_TRANSITION' using errcode = '22023';
  end if;

  update public.app_releases
  set store_available_at = coalesce(store_available_at, now()),
      store_confirmed_by = auth.uid(),
      current_version = current_version + 1
  where id = p_release_id
  returning current_version into v_version;

  perform public.release_record_version(p_release_id, v_version,
                                        'store_confirmed');
  perform public.log_admin_audit(
    'release.store_confirmed', 'success', 'app_releases', v_row.public_id,
    null, null,
    jsonb_build_object('platform', v_row.platform,
                       'versionName', v_row.version_name,
                       'buildNumber', v_row.build_number),
    null, null);

  return jsonb_build_object('version', v_version, 'storeConfirmed', true);
end;
$$;

revoke all on function public.confirm_ops_release_store_availability(
  uuid, integer) from public, anon;
grant execute on function public.confirm_ops_release_store_availability(
  uuid, integer) to authenticated;
grant execute on function public.confirm_ops_release_store_availability(
  uuid, integer) to service_role;

-- ------------------------------------------------------------
-- 17. 更新ポリシー
-- ------------------------------------------------------------
create or replace function public.policy_fetch_locked(
  p_policy_id uuid,
  p_expected_version integer
) returns public.app_update_policies
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.app_update_policies%rowtype;
begin
  select * into v_row from public.app_update_policies
  where id = p_policy_id for update;
  if not found then
    raise exception 'OPS_UPDATE_POLICY_NOT_FOUND' using errcode = 'P0002';
  end if;
  if p_expected_version is null
     or v_row.current_version is distinct from p_expected_version then
    raise exception 'OPS_RELEASE_VERSION_CONFLICT' using errcode = '40001';
  end if;
  return v_row;
end;
$$;

revoke all on function public.policy_fetch_locked(uuid, integer)
  from public, anon, authenticated;
grant execute on function public.policy_fetch_locked(uuid, integer)
  to service_role;

create or replace function public.policy_record_version(
  p_policy_id uuid,
  p_version integer,
  p_reason text
) returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.app_update_policies%rowtype;
begin
  select * into v_row from public.app_update_policies where id = p_policy_id;

  insert into public.app_update_policy_versions (
    policy_id, version, snapshot, change_reason, created_by
  ) values (
    p_policy_id, p_version,
    jsonb_build_object(
      'platform', v_row.platform,
      'mode', v_row.mode,
      'minimumBuildNumber', v_row.minimum_build_number,
      'recommendedBuildNumber', v_row.recommended_build_number,
      'status', v_row.status,
      'effectiveAt', v_row.effective_at,
      'graceUntil', v_row.grace_until,
      'storeAvailabilityConfirmed', v_row.store_availability_confirmed),
    left(p_reason, 300), auth.uid()
  )
  on conflict (policy_id, version) do nothing;
end;
$$;

revoke all on function public.policy_record_version(uuid, integer, text)
  from public, anon, authenticated;
grant execute on function public.policy_record_version(uuid, integer, text)
  to service_role;

-- required 有効化条件をまとめて検証する（問題コードの配列を返す）。
create or replace function public.validate_ops_update_policy(p_policy_id uuid)
returns text[]
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_row public.app_update_policies%rowtype;
  v_release public.app_releases%rowtype;
  v_issues text[] := '{}';
begin
  select * into v_row from public.app_update_policies where id = p_policy_id;
  if not found then
    raise exception 'OPS_UPDATE_POLICY_NOT_FOUND' using errcode = 'P0002';
  end if;

  if v_row.mode = 'recommended'
     and v_row.recommended_build_number is null then
    v_issues := array_append(v_issues, 'recommended_build_required');
  end if;

  if v_row.mode = 'required' then
    if v_row.minimum_build_number is null then
      v_issues := array_append(v_issues, 'minimum_build_required');
    end if;
    if v_row.effective_at is null then
      v_issues := array_append(v_issues, 'effective_at_required');
    end if;
    if v_row.grace_until is null then
      v_issues := array_append(v_issues, 'grace_required');
    end if;
    if not v_row.store_availability_confirmed then
      v_issues := array_append(v_issues, 'store_not_confirmed');
    end if;

    if v_row.target_release_id is null then
      v_issues := array_append(v_issues, 'target_release_required');
    else
      select * into v_release from public.app_releases
      where id = v_row.target_release_id;
      if not found then
        v_issues := array_append(v_issues, 'target_release_required');
      else
        if v_release.platform <> v_row.platform then
          v_issues := array_append(v_issues, 'target_platform_mismatch');
        end if;
        -- **ストアに更新版が存在することを要求する。**
        if v_release.status not in ('store_approved', 'live') then
          v_issues := array_append(v_issues, 'target_release_not_available');
        end if;
        if v_release.store_available_at is null then
          v_issues := array_append(v_issues, 'store_not_confirmed');
        end if;
        -- minimum は target の Build を超えられない。
        if v_row.minimum_build_number is not null
           and v_row.minimum_build_number > v_release.build_number then
          v_issues := array_append(v_issues, 'minimum_exceeds_target');
        end if;
      end if;
    end if;

    -- Grace は原則 24 時間以上。0 時間は owner 承認 + 固定理由のときだけ。
    if v_row.effective_at is not null and v_row.grace_until is not null
       and v_row.grace_until < v_row.effective_at + interval '24 hours'
       and v_row.zero_grace_reason_code is null then
      v_issues := array_append(v_issues, 'grace_too_short');
    end if;
  end if;

  return v_issues;
end;
$$;

revoke all on function public.validate_ops_update_policy(uuid)
  from public, anon;
grant execute on function public.validate_ops_update_policy(uuid)
  to authenticated;
grant execute on function public.validate_ops_update_policy(uuid)
  to service_role;

create or replace function public.get_ops_update_policies(
  p_platform text,
  p_status text,
  p_limit integer
) returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case when public.has_admin_permission('release.read') then
    coalesce(jsonb_agg(row_to_json(t) order by t."createdAt" desc), '[]'::jsonb)
  else null end
  from (
    select p.id,
           p.public_id as "publicId",
           p.platform,
           p.mode,
           p.status,
           p.title,
           p.minimum_build_number as "minimumBuildNumber",
           p.recommended_build_number as "recommendedBuildNumber",
           p.store_availability_confirmed as "storeAvailabilityConfirmed",
           p.current_version as "version",
           to_char(p.effective_at at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "effectiveAt",
           to_char(p.grace_until at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "graceUntil",
           to_char(p.created_at at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "createdAt"
    from public.app_update_policies p
    where (p_platform is null or p.platform = p_platform)
      and (p_status is null or p.status = p_status)
    order by p.created_at desc
    limit greatest(1, least(coalesce(p_limit, 50), 200))
  ) t;
$$;

revoke all on function public.get_ops_update_policies(text, text, integer)
  from public, anon;
grant execute on function public.get_ops_update_policies(text, text, integer)
  to authenticated;
grant execute on function public.get_ops_update_policies(text, text, integer)
  to service_role;

create or replace function public.get_ops_update_policy(p_policy_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_row public.app_update_policies%rowtype;
begin
  perform public.release_require('release.read');

  select * into v_row from public.app_update_policies where id = p_policy_id;
  if not found then
    raise exception 'OPS_UPDATE_POLICY_NOT_FOUND' using errcode = 'P0002';
  end if;

  return jsonb_build_object(
    'id', v_row.id,
    'publicId', v_row.public_id,
    'platform', v_row.platform,
    'mode', v_row.mode,
    'status', v_row.status,
    'title', v_row.title,
    'message', v_row.message,
    'minimumVersionName', v_row.minimum_version_name,
    'minimumBuildNumber', v_row.minimum_build_number,
    'recommendedVersionName', v_row.recommended_version_name,
    'recommendedBuildNumber', v_row.recommended_build_number,
    'targetReleaseId', v_row.target_release_id,
    'targetRelease', (
      select jsonb_build_object(
        'publicId', r.public_id, 'platform', r.platform,
        'versionName', r.version_name, 'buildNumber', r.build_number,
        'status', r.status,
        'storeConfirmed', r.store_available_at is not null)
      from public.app_releases r where r.id = v_row.target_release_id),
    'storeAvailabilityConfirmed', v_row.store_availability_confirmed,
    'zeroGraceReasonCode', v_row.zero_grace_reason_code,
    'effectiveAt', to_char(v_row.effective_at at time zone 'utc',
                           'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'expiresAt', to_char(v_row.expires_at at time zone 'utc',
                         'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'graceUntil', to_char(v_row.grace_until at time zone 'utc',
                          'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'version', v_row.current_version,
    'isOwnPolicy', v_row.requested_by = auth.uid(),
    'issues', to_jsonb(public.validate_ops_update_policy(p_policy_id)),
    'approvals', coalesce((
      select jsonb_agg(jsonb_build_object(
        'status', a.status,
        'requestNote', a.request_note,
        'reviewNote', a.review_note,
        'isOwnRequest', a.requested_by = auth.uid(),
        'requestedAt', to_char(a.requested_at at time zone 'utc',
                               'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
        'reviewedAt', to_char(a.reviewed_at at time zone 'utc',
                              'YYYY-MM-DD"T"HH24:MI:SS"Z"')
      ) order by a.requested_at desc)
      from public.release_approvals a where a.policy_id = p_policy_id
    ), '[]'::jsonb),
    'versions', coalesce((
      select jsonb_agg(jsonb_build_object(
        'version', v.version,
        'snapshot', v.snapshot,
        'changeReason', v.change_reason,
        'createdAt', to_char(v.created_at at time zone 'utc',
                             'YYYY-MM-DD"T"HH24:MI:SS"Z"')
      ) order by v.version desc)
      from (
        select * from public.app_update_policy_versions
        where policy_id = p_policy_id order by version desc limit 20
      ) v
    ), '[]'::jsonb)
  );
end;
$$;

revoke all on function public.get_ops_update_policy(uuid) from public, anon;
grant execute on function public.get_ops_update_policy(uuid) to authenticated;
grant execute on function public.get_ops_update_policy(uuid) to service_role;

create or replace function public.create_ops_update_policy(
  p_platform text,
  p_mode text,
  p_title text,
  p_message text,
  p_minimum_version_name text,
  p_minimum_build_number integer,
  p_recommended_version_name text,
  p_recommended_build_number integer,
  p_target_release_id uuid,
  p_effective_at timestamptz,
  p_expires_at timestamptz,
  p_grace_until timestamptz,
  p_zero_grace_reason_code text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
  v_public_id text;
  v_release public.app_releases%rowtype;
begin
  perform public.release_require('release.policy.write');

  if p_platform not in ('android', 'ios') then
    raise exception 'OPS_UPDATE_POLICY_INVALID_VERSION' using errcode = '22023';
  end if;
  if p_mode not in ('none', 'recommended', 'required') then
    raise exception 'OPS_UPDATE_POLICY_INVALID_VERSION' using errcode = '22023';
  end if;

  -- **HTML / 画像 / 外部 URL を許可しない。**
  perform public.release_assert_safe_text(p_title);
  perform public.release_assert_safe_text(p_message);
  perform public.assert_no_sensitive_text('title', p_title);
  perform public.assert_no_sensitive_text('message', p_message);

  if p_target_release_id is not null then
    select * into v_release from public.app_releases
    where id = p_target_release_id;
    if not found or v_release.platform <> p_platform then
      raise exception 'OPS_UPDATE_POLICY_INVALID_VERSION' using errcode = '22023';
    end if;
  end if;

  v_public_id := public.generate_release_public_id('UPD');

  insert into public.app_update_policies (
    public_id, platform, mode, title, message,
    minimum_version_name, minimum_build_number,
    recommended_version_name, recommended_build_number,
    target_release_id, effective_at, expires_at, grace_until,
    zero_grace_reason_code, status, requested_by
  ) values (
    v_public_id, p_platform, p_mode, left(p_title, 60), left(p_message, 400),
    nullif(p_minimum_version_name, ''), p_minimum_build_number,
    nullif(p_recommended_version_name, ''), p_recommended_build_number,
    p_target_release_id, p_effective_at, p_expires_at, p_grace_until,
    nullif(p_zero_grace_reason_code, ''), 'draft', auth.uid()
  ) returning id into v_id;

  perform public.policy_record_version(v_id, 1, 'created');
  perform public.log_admin_audit(
    'release.policy_created', 'success', 'app_update_policies', v_public_id,
    null, null,
    jsonb_build_object('platform', p_platform, 'mode', p_mode,
                       'minimumBuildNumber', p_minimum_build_number),
    null, null);

  return jsonb_build_object('id', v_id, 'publicId', v_public_id, 'version', 1);
end;
$$;

revoke all on function public.create_ops_update_policy(
  text, text, text, text, text, integer, text, integer, uuid,
  timestamptz, timestamptz, timestamptz, text) from public, anon;
grant execute on function public.create_ops_update_policy(
  text, text, text, text, text, integer, text, integer, uuid,
  timestamptz, timestamptz, timestamptz, text) to authenticated;
grant execute on function public.create_ops_update_policy(
  text, text, text, text, text, integer, text, integer, uuid,
  timestamptz, timestamptz, timestamptz, text) to service_role;

create or replace function public.update_ops_update_policy(
  p_policy_id uuid,
  p_mode text,
  p_title text,
  p_message text,
  p_minimum_version_name text,
  p_minimum_build_number integer,
  p_recommended_version_name text,
  p_recommended_build_number integer,
  p_target_release_id uuid,
  p_effective_at timestamptz,
  p_expires_at timestamptz,
  p_grace_until timestamptz,
  p_zero_grace_reason_code text,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.app_update_policies%rowtype;
  v_version integer;
begin
  perform public.release_require('release.policy.write');

  perform public.release_assert_safe_text(p_title);
  perform public.release_assert_safe_text(p_message);
  perform public.assert_no_sensitive_text('title', p_title);
  perform public.assert_no_sensitive_text('message', p_message);

  v_row := public.policy_fetch_locked(p_policy_id, p_expected_version);

  -- 有効化済み・取消済みは編集させない（履歴の意味を守る）。
  if v_row.status in ('active', 'cancelled', 'superseded', 'expired') then
    raise exception 'OPS_RELEASE_INVALID_TRANSITION' using errcode = '22023';
  end if;

  update public.app_update_policies
  set mode = coalesce(p_mode, mode),
      title = left(coalesce(p_title, title), 60),
      message = left(coalesce(p_message, message), 400),
      minimum_version_name = nullif(p_minimum_version_name, ''),
      minimum_build_number = p_minimum_build_number,
      recommended_version_name = nullif(p_recommended_version_name, ''),
      recommended_build_number = p_recommended_build_number,
      target_release_id = p_target_release_id,
      effective_at = p_effective_at,
      expires_at = p_expires_at,
      grace_until = p_grace_until,
      zero_grace_reason_code = nullif(p_zero_grace_reason_code, ''),
      -- 内容が変わったらストア確認をやり直す。
      store_availability_confirmed = false,
      store_availability_confirmed_at = null,
      status = 'draft',
      approved_by = null,
      current_version = current_version + 1
  where id = p_policy_id
  returning current_version into v_version;

  perform public.policy_record_version(p_policy_id, v_version, 'updated');
  perform public.log_admin_audit(
    'release.policy_updated', 'success', 'app_update_policies',
    v_row.public_id, null,
    jsonb_build_object('mode', v_row.mode, 'status', v_row.status),
    jsonb_build_object('mode', coalesce(p_mode, v_row.mode),
                       'status', 'draft'),
    null, null);

  return jsonb_build_object('version', v_version, 'status', 'draft');
end;
$$;

revoke all on function public.update_ops_update_policy(
  uuid, text, text, text, text, integer, text, integer, uuid,
  timestamptz, timestamptz, timestamptz, text, integer) from public, anon;
grant execute on function public.update_ops_update_policy(
  uuid, text, text, text, text, integer, text, integer, uuid,
  timestamptz, timestamptz, timestamptz, text, integer) to authenticated;
grant execute on function public.update_ops_update_policy(
  uuid, text, text, text, text, integer, text, integer, uuid,
  timestamptz, timestamptz, timestamptz, text, integer) to service_role;

-- Policy 側のストア公開確認。target Release の確認記録を引き継ぐ。
create or replace function public.confirm_ops_update_policy_store(
  p_policy_id uuid,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.app_update_policies%rowtype;
  v_release public.app_releases%rowtype;
  v_version integer;
begin
  perform public.release_require('release.store.confirm');

  v_row := public.policy_fetch_locked(p_policy_id, p_expected_version);

  if v_row.target_release_id is null then
    raise exception 'OPS_UPDATE_POLICY_STORE_NOT_CONFIRMED'
      using errcode = '22023';
  end if;
  select * into v_release from public.app_releases
  where id = v_row.target_release_id;
  -- **対象 Release 自体のストア公開確認が先。**
  if not found or v_release.store_available_at is null then
    raise exception 'OPS_UPDATE_POLICY_STORE_NOT_CONFIRMED'
      using errcode = '22023';
  end if;

  update public.app_update_policies
  set store_availability_confirmed = true,
      store_availability_confirmed_at = now(),
      current_version = current_version + 1
  where id = p_policy_id
  returning current_version into v_version;

  perform public.policy_record_version(p_policy_id, v_version,
                                       'store_confirmed');
  perform public.log_admin_audit(
    'release.policy_updated', 'success', 'app_update_policies',
    v_row.public_id, null, null,
    jsonb_build_object('storeAvailabilityConfirmed', true),
    null, null);

  return jsonb_build_object('version', v_version, 'storeConfirmed', true);
end;
$$;

revoke all on function public.confirm_ops_update_policy_store(uuid, integer)
  from public, anon;
grant execute on function public.confirm_ops_update_policy_store(uuid, integer)
  to authenticated;
grant execute on function public.confirm_ops_update_policy_store(uuid, integer)
  to service_role;

create or replace function public.request_ops_update_policy_approval(
  p_policy_id uuid,
  p_request_note text,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.app_update_policies%rowtype;
  v_issues text[];
  v_version integer;
begin
  perform public.release_require('release.policy.write');
  perform public.assert_no_sensitive_text('request_note', p_request_note);

  v_row := public.policy_fetch_locked(p_policy_id, p_expected_version);

  if v_row.status not in ('draft', 'pending_approval') then
    raise exception 'OPS_RELEASE_INVALID_TRANSITION' using errcode = '22023';
  end if;

  v_issues := public.validate_ops_update_policy(p_policy_id);
  if array_length(v_issues, 1) > 0 then
    if 'store_not_confirmed' = any(v_issues) then
      raise exception 'OPS_UPDATE_POLICY_STORE_NOT_CONFIRMED'
        using errcode = '22023';
    end if;
    if 'grace_required' = any(v_issues)
       or 'grace_too_short' = any(v_issues) then
      raise exception 'OPS_UPDATE_POLICY_GRACE_REQUIRED' using errcode = '22023';
    end if;
    raise exception 'OPS_UPDATE_POLICY_INVALID_VERSION' using errcode = '22023';
  end if;

  insert into public.release_approvals (
    approval_type, policy_id, status, requested_by, request_note
  ) values (
    'required_update_policy', p_policy_id, 'pending', auth.uid(),
    left(p_request_note, 300)
  );

  update public.app_update_policies
  set status = 'pending_approval', current_version = current_version + 1
  where id = p_policy_id
  returning current_version into v_version;

  perform public.policy_record_version(p_policy_id, v_version,
                                       'approval_requested');
  perform public.log_admin_audit(
    'release.policy_updated', 'success', 'app_update_policies',
    v_row.public_id, null,
    jsonb_build_object('status', v_row.status),
    jsonb_build_object('status', 'pending_approval'), null, null);

  return jsonb_build_object('version', v_version, 'status', 'pending_approval');
end;
$$;

revoke all on function public.request_ops_update_policy_approval(
  uuid, text, integer) from public, anon;
grant execute on function public.request_ops_update_policy_approval(
  uuid, text, integer) to authenticated;
grant execute on function public.request_ops_update_policy_approval(
  uuid, text, integer) to service_role;

-- 承認。**Policy 作成者本人・申請者本人は承認できない。**
create or replace function public.approve_ops_update_policy(
  p_policy_id uuid,
  p_review_note text,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.app_update_policies%rowtype;
  v_approval public.release_approvals%rowtype;
  v_role text;
  v_version integer;
begin
  perform public.release_require('release.approve');
  perform public.assert_no_sensitive_text('review_note', p_review_note);

  v_row := public.policy_fetch_locked(p_policy_id, p_expected_version);

  if v_row.status <> 'pending_approval' then
    raise exception 'OPS_RELEASE_INVALID_TRANSITION' using errcode = '22023';
  end if;

  -- **必須更新 Policy 作成者の自己承認を禁止する。**
  if v_row.requested_by = auth.uid() then
    raise exception 'OPS_UPDATE_POLICY_SELF_APPROVAL_FORBIDDEN'
      using errcode = '42501';
  end if;

  select * into v_approval from public.release_approvals
  where policy_id = p_policy_id
    and approval_type = 'required_update_policy' and status = 'pending'
  order by requested_at desc limit 1 for update;
  if not found then
    raise exception 'OPS_UPDATE_POLICY_NOT_FOUND' using errcode = 'P0002';
  end if;
  if v_approval.requested_by = auth.uid() then
    raise exception 'OPS_UPDATE_POLICY_SELF_APPROVAL_FORBIDDEN'
      using errcode = '42501';
  end if;

  -- Grace 0（24 時間未満）は owner だけが承認できる。
  if v_row.mode = 'required' and v_row.zero_grace_reason_code is not null then
    select role into v_role from public.admin_users where user_id = auth.uid();
    if v_role is distinct from 'owner' then
      raise exception 'OPS_RELEASE_FORBIDDEN' using errcode = '42501';
    end if;
  end if;

  update public.release_approvals
  set status = 'approved', reviewed_by = auth.uid(), reviewed_at = now(),
      review_note = left(p_review_note, 300)
  where id = v_approval.id;

  update public.app_update_policies
  set status = 'approved', approved_by = auth.uid(),
      current_version = current_version + 1
  where id = p_policy_id
  returning current_version into v_version;

  perform public.policy_record_version(p_policy_id, v_version, 'approved');
  perform public.log_admin_audit(
    'release.policy_approved', 'success', 'app_update_policies',
    v_row.public_id, null,
    jsonb_build_object('status', v_row.status),
    jsonb_build_object('status', 'approved', 'mode', v_row.mode), null, null);

  return jsonb_build_object('version', v_version, 'status', 'approved');
end;
$$;

revoke all on function public.approve_ops_update_policy(uuid, text, integer)
  from public, anon;
grant execute on function public.approve_ops_update_policy(uuid, text, integer)
  to authenticated;
grant execute on function public.approve_ops_update_policy(uuid, text, integer)
  to service_role;

-- 有効化。**自動では有効化しない**（必ずこの RPC を人が呼ぶ）。
create or replace function public.activate_ops_update_policy(
  p_policy_id uuid,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.app_update_policies%rowtype;
  v_issues text[];
  v_version integer;
begin
  perform public.release_require('release.policy.write');

  v_row := public.policy_fetch_locked(p_policy_id, p_expected_version);

  if v_row.status <> 'approved' then
    raise exception 'OPS_UPDATE_POLICY_ACTIVATION_FAILED' using errcode = '22023';
  end if;
  -- 承認者が居ないものは有効化できない（別管理者承認が必須）。
  if v_row.approved_by is null or v_row.approved_by = v_row.requested_by then
    raise exception 'OPS_UPDATE_POLICY_SELF_APPROVAL_FORBIDDEN'
      using errcode = '42501';
  end if;

  v_issues := public.validate_ops_update_policy(p_policy_id);
  if array_length(v_issues, 1) > 0 then
    raise exception 'OPS_UPDATE_POLICY_ACTIVATION_FAILED' using errcode = '22023';
  end if;

  -- 同じ platform の既存 active は superseded にする。
  update public.app_update_policies
  set status = 'superseded', current_version = current_version + 1
  where platform = v_row.platform and status = 'active' and id <> p_policy_id;

  update public.app_update_policies
  set status = 'active', activated_by = auth.uid(),
      current_version = current_version + 1
  where id = p_policy_id
  returning current_version into v_version;

  perform public.policy_record_version(p_policy_id, v_version, 'activated');
  perform public.log_admin_audit(
    'release.policy_activated', 'success', 'app_update_policies',
    v_row.public_id, null,
    jsonb_build_object('status', v_row.status),
    jsonb_build_object('status', 'active', 'mode', v_row.mode,
                       'minimumBuildNumber', v_row.minimum_build_number),
    null, null);

  perform public.rebuild_public_release_snapshot();

  return jsonb_build_object('version', v_version, 'status', 'active');
end;
$$;

revoke all on function public.activate_ops_update_policy(uuid, integer)
  from public, anon;
grant execute on function public.activate_ops_update_policy(uuid, integer)
  to authenticated;
grant execute on function public.activate_ops_update_policy(uuid, integer)
  to service_role;

-- 取消。**即座に Snapshot を再生成する。**
create or replace function public.cancel_ops_update_policy(
  p_policy_id uuid,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.app_update_policies%rowtype;
  v_version integer;
begin
  perform public.release_require('release.policy.write');

  v_row := public.policy_fetch_locked(p_policy_id, p_expected_version);

  if v_row.status in ('cancelled', 'superseded', 'expired') then
    raise exception 'OPS_RELEASE_INVALID_TRANSITION' using errcode = '22023';
  end if;

  update public.app_update_policies
  set status = 'cancelled', cancelled_by = auth.uid(),
      current_version = current_version + 1
  where id = p_policy_id
  returning current_version into v_version;

  perform public.policy_record_version(p_policy_id, v_version, 'cancelled');
  perform public.log_admin_audit(
    'release.policy_cancelled', 'success', 'app_update_policies',
    v_row.public_id, null,
    jsonb_build_object('status', v_row.status),
    jsonb_build_object('status', 'cancelled'), null, null);

  perform public.rebuild_public_release_snapshot();

  return jsonb_build_object('version', v_version, 'status', 'cancelled');
end;
$$;

revoke all on function public.cancel_ops_update_policy(uuid, integer)
  from public, anon;
grant execute on function public.cancel_ops_update_policy(uuid, integer)
  to authenticated;
grant execute on function public.cancel_ops_update_policy(uuid, integer)
  to service_role;

-- ------------------------------------------------------------
-- 18. 公開 Snapshot
--
-- **公開しない**: Internal Summary / Checklist / Admin ID /
-- Approval 履歴 / Commit / Branch / Build 内部 Reference /
-- Store Reference / Secret / Store URL。
-- ------------------------------------------------------------
create or replace function public.build_public_release_payload()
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
    -- Platform 別の更新ポリシー（有効期間内の active だけ）。
    'updatePolicies', coalesce((
      select jsonb_object_agg(p.platform, jsonb_build_object(
        'policyId', p.public_id,
        'mode', p.mode,
        'minimumBuildNumber', p.minimum_build_number,
        'minimumVersionName', p.minimum_version_name,
        'recommendedBuildNumber', p.recommended_build_number,
        'recommendedVersionName', p.recommended_version_name,
        'title', p.title,
        'message', p.message,
        'effectiveAt', to_char(p.effective_at at time zone 'utc',
                               'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
        'graceUntil', to_char(p.grace_until at time zone 'utc',
                              'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
        'expiresAt', to_char(p.expires_at at time zone 'utc',
                             'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
        'policyVersion', p.current_version))
      from public.app_update_policies p
      where p.status = 'active'
        and (p.effective_at is null or p.effective_at <= now())
        and (p.expires_at is null or p.expires_at > now())
    ), '{}'::jsonb),
    -- Platform 別の最新 live Release。
    'latestReleases', coalesce((
      select jsonb_object_agg(t.platform, jsonb_build_object(
        'versionName', t."versionName",
        'buildNumber', t."buildNumber",
        'releasedAt', t."releasedAt",
        'releaseNotes', t."releaseNotes"))
      from (
        select distinct on (r.platform)
               r.platform,
               r.version_name as "versionName",
               r.build_number as "buildNumber",
               to_char(r.store_available_at at time zone 'utc',
                       'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "releasedAt",
               r.public_release_notes as "releaseNotes"
        from public.app_releases r
        where r.status = 'live' and r.channel = 'production'
        order by r.platform, r.build_number desc
      ) t
    ), '{}'::jsonb),
    -- 直近の公開履歴（新機能画面用・5 件まで）。
    'recentReleases', coalesce((
      select jsonb_agg(row_to_json(h) order by h."buildNumber" desc)
      from (
        select r.platform,
               r.version_name as "versionName",
               r.build_number as "buildNumber",
               to_char(r.store_available_at at time zone 'utc',
                       'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "releasedAt",
               r.public_release_notes as "releaseNotes"
        from public.app_releases r
        where r.status in ('live', 'superseded')
          and r.channel = 'production'
          and r.public_release_notes is not null
        order by r.build_number desc
        limit 5
      ) h
    ), '[]'::jsonb)
  );
$$;

revoke all on function public.build_public_release_payload()
  from public, anon, authenticated;
grant execute on function public.build_public_release_payload()
  to service_role;

create or replace function public.rebuild_public_release_snapshot()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_payload jsonb;
  v_version bigint;
  v_checksum text;
begin
  -- ブラウザから直接呼ばれる場合は権限を要求する。
  -- service_role（auth.uid() が無い）からの呼び出しは通す。
  if auth.uid() is not null
     and not (public.has_admin_permission('release.write')
              or public.has_admin_permission('release.policy.write')) then
    raise exception 'OPS_RELEASE_FORBIDDEN' using errcode = '42501';
  end if;

  v_payload := public.build_public_release_payload();
  v_version := nextval('public.release_snapshot_version_seq');
  v_checksum := md5(v_payload::text);

  v_payload := jsonb_set(v_payload, '{snapshotVersion}', to_jsonb(v_version));

  insert into public.public_release_snapshots (
    snapshot_version, payload, checksum, release_count, required_policy_count
  ) values (
    v_version, v_payload, v_checksum,
    (select count(*)::integer from public.app_releases where status = 'live'),
    (select count(*)::integer from public.app_update_policies
     where status = 'active' and mode = 'required')
  );

  -- Audit は service_role 経由（auth.uid() なし）だと失敗しうる。
  -- Snapshot の生成自体は成功させたいので、この呼び出しだけを守る。
  begin
    perform public.log_admin_audit(
      'release.snapshot_rebuilt', 'success', 'public_release_snapshots',
      v_version::text, null, null,
      jsonb_build_object('snapshotVersion', v_version), null, null);
  exception
    when others then
      null;
  end;

  return jsonb_build_object('snapshotVersion', v_version,
                            'checksum', v_checksum);
end;
$$;

revoke all on function public.rebuild_public_release_snapshot()
  from public, anon;
grant execute on function public.rebuild_public_release_snapshot()
  to authenticated;
grant execute on function public.rebuild_public_release_snapshot()
  to service_role;

-- 公開取得（Edge Function から service_role で呼ぶ）。
create or replace function public.get_public_release_snapshot(
  p_current_version bigint,
  p_checksum text
) returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_row public.public_release_snapshots%rowtype;
begin
  select * into v_row from public.public_release_snapshots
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

revoke all on function public.get_public_release_snapshot(bigint, text)
  from public, anon, authenticated;
grant execute on function public.get_public_release_snapshot(bigint, text)
  to service_role;

-- ------------------------------------------------------------
-- 19. 初期 Snapshot（Policy が無い状態＝更新案内なし）
-- ------------------------------------------------------------
do $$
begin
  if not exists (select 1 from public.public_release_snapshots) then
    insert into public.public_release_snapshots (
      snapshot_version, payload, checksum
    )
    select v.version,
           jsonb_set(public.build_public_release_payload(),
                     '{snapshotVersion}', to_jsonb(v.version)),
           md5(public.build_public_release_payload()::text)
    from (select nextval('public.release_snapshot_version_seq') as version) v;
  end if;
end;
$$;
