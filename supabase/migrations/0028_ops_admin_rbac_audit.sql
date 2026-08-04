-- =============================================================
-- CLOSETTA Phase OPS-1 : 管理Web（CLOSETTA Ops）向け RBAC・AAL2・監査ログ
--
-- 既存（Phase 5.29 / 0016_admin_dashboard.sql）の
--   - public.admin_users
--   - public.is_admin()
-- を **壊さずに拡張** する。
--
-- 方針（実装指示書 OPS-1 §2 / §8 / §10 / §15）:
--  1. 管理者権限はブラウザから付与できない
--     （admin_users の insert/update/delete ポリシーは今回も作らない）
--  2. 管理者判定は UI ではなくサーバー（RLS + security definer）で行う
--  3. 高権限操作は AAL2（TOTP MFA 済みセッション）を必須にする
--  4. 監査ログは security definer 経由でのみ INSERT。UPDATE / DELETE 不可
--  5. 監査ログに Token・メール全文・問い合わせ本文を保存しない
--     （assert_no_sensitive_text() で SQL 側から拒否する）
--  6. 既存 RLS（0025 / 0026 の is_admin() 依存）を弱めない
--
-- 冪等に書く（何度実行しても同じ結果になる）。
-- =============================================================

-- ------------------------------------------------------------
-- 1. admin_users の拡張（案A: 既存テーブル拡張）
--
-- 既存 admin_users は user_id 主キー + role + created_by を持つため、
-- 別途 admin_user_roles を作ると 1:1 の重複になる。ADR-002 参照。
-- ------------------------------------------------------------
alter table public.admin_users
  add column if not exists is_active boolean not null default true;
alter table public.admin_users
  add column if not exists display_name text;
alter table public.admin_users
  add column if not exists updated_at timestamptz not null default now();

-- role の許可値を拡張する（既存値 owner / support / readonly はそのまま有効）。
alter table public.admin_users
  drop constraint if exists admin_users_role_check;
alter table public.admin_users
  add constraint admin_users_role_check
  check (role in ('owner', 'operations_admin', 'support', 'billing', 'readonly'));

-- display_name は表示用の短いラベル。メール・本名を入れない運用とし、
-- 長さでも歯止めをかける（監査ログ・Ops 画面に出るため）。
alter table public.admin_users
  drop constraint if exists admin_users_display_name_check;
alter table public.admin_users
  add constraint admin_users_display_name_check
  check (display_name is null
         or (length(display_name) between 1 and 40 and display_name !~ '@'));

drop trigger if exists set_admin_users_updated_at on public.admin_users;
create trigger set_admin_users_updated_at
  before update on public.admin_users
  for each row execute function public.set_updated_at();

create index if not exists admin_users_active_idx
  on public.admin_users(is_active);

-- 既存 is_admin() を「無効化されていない管理者」に限定する。
-- is_active の既定値は true のため、既存の管理者は影響を受けない
-- （＝互換）。無効化した管理者は Flutter 側の管理画面からも締め出される
-- ＝ 権限を弱めるのではなく強める変更。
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
      and is_active
  );
$$;

revoke all on function public.is_admin() from public;
revoke all on function public.is_admin() from anon;
grant execute on function public.is_admin() to authenticated;
grant execute on function public.is_admin() to service_role;

-- ------------------------------------------------------------
-- 2. Permission カタログと Role マッピング
--
-- RLS を有効化したうえで **ポリシーを一切作らない**。
-- ＝ authenticated / anon からは直接読めず、
--   security definer 関数（has_admin_permission 等）経由でのみ参照される。
-- ------------------------------------------------------------
create table if not exists public.admin_permissions (
  permission_key text primary key,
  description text not null,
  created_at timestamptz not null default now(),
  constraint admin_permissions_key_format
    check (permission_key ~ '^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$')
);

create table if not exists public.admin_role_permissions (
  role text not null,
  permission_key text not null
    references public.admin_permissions(permission_key) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (role, permission_key),
  constraint admin_role_permissions_role_check
    check (role in ('owner', 'operations_admin', 'support', 'billing', 'readonly'))
);

alter table public.admin_permissions enable row level security;
alter table public.admin_role_permissions enable row level security;

revoke all on table public.admin_permissions from public, anon, authenticated;
revoke all on table public.admin_role_permissions from public, anon, authenticated;
grant select, insert, update, delete on table public.admin_permissions to service_role;
grant select, insert, update, delete on table public.admin_role_permissions to service_role;

-- Permission 初期定義（実装指示書 §8.3）。
insert into public.admin_permissions (permission_key, description) values
  ('dashboard.read',       'Ops ダッシュボードの閲覧'),
  ('audit.read',           '監査ログの閲覧'),
  ('system.read',          'システム状態画面の閲覧'),
  ('faq.read',             'FAQ の閲覧（OPS-2）'),
  ('faq.write',            'FAQ の編集（OPS-2）'),
  ('ticket.read',          '問い合わせの閲覧（OPS-3）'),
  ('ticket.reply',         '問い合わせへの返信（OPS-3）'),
  ('notification.read',    '通知配信履歴の閲覧（OPS-NOTIFY）'),
  ('notification.preview', '通知配信のプレビュー / dryRun（OPS-NOTIFY）'),
  ('notification.send',    '通知の実配信（OPS-NOTIFY）'),
  ('incident.read',        'インシデントの閲覧（後続Phase）'),
  ('incident.write',       'インシデントの編集（後続Phase）'),
  ('billing.read',         '課金状況の閲覧（後続Phase）'),
  ('refund.approve',       '返金の承認（後続Phase）'),
  ('ai.read',              'AI Provider 設定の閲覧（後続Phase）'),
  ('ai.route.write',       'AI ルーティングの変更（後続Phase）'),
  ('release.read',         'リリース情報の閲覧（後続Phase）'),
  ('release.write',        'リリース情報の編集（後続Phase）'),
  ('user.sensitive.read',  '利用者の機微情報の閲覧（後続Phase）'),
  ('admin.manage',         '管理者アカウントの管理')
on conflict (permission_key) do update
  set description = excluded.description;

-- Role → Permission の初期マッピング。
-- 後続Phase用の権限を無条件 true にしない（§8.3）。
insert into public.admin_role_permissions (role, permission_key) values
  -- owner: 全権限
  ('owner', 'dashboard.read'),
  ('owner', 'audit.read'),
  ('owner', 'system.read'),
  ('owner', 'faq.read'),
  ('owner', 'faq.write'),
  ('owner', 'ticket.read'),
  ('owner', 'ticket.reply'),
  ('owner', 'notification.read'),
  ('owner', 'notification.preview'),
  ('owner', 'notification.send'),
  ('owner', 'incident.read'),
  ('owner', 'incident.write'),
  ('owner', 'billing.read'),
  ('owner', 'refund.approve'),
  ('owner', 'ai.read'),
  ('owner', 'ai.route.write'),
  ('owner', 'release.read'),
  ('owner', 'release.write'),
  ('owner', 'user.sensitive.read'),
  ('owner', 'admin.manage'),
  -- operations_admin: 運用全般（返金・機微情報・管理者管理は持たない）
  ('operations_admin', 'dashboard.read'),
  ('operations_admin', 'audit.read'),
  ('operations_admin', 'system.read'),
  ('operations_admin', 'faq.read'),
  ('operations_admin', 'faq.write'),
  ('operations_admin', 'ticket.read'),
  ('operations_admin', 'ticket.reply'),
  ('operations_admin', 'notification.read'),
  ('operations_admin', 'notification.preview'),
  ('operations_admin', 'notification.send'),
  ('operations_admin', 'incident.read'),
  ('operations_admin', 'incident.write'),
  ('operations_admin', 'ai.read'),
  ('operations_admin', 'release.read'),
  ('operations_admin', 'release.write'),
  -- support: 問い合わせ対応中心（配信実行・監査ログは持たない）
  ('support', 'dashboard.read'),
  ('support', 'system.read'),
  ('support', 'faq.read'),
  ('support', 'ticket.read'),
  ('support', 'ticket.reply'),
  ('support', 'notification.read'),
  ('support', 'incident.read'),
  -- billing: 課金・返金
  ('billing', 'dashboard.read'),
  ('billing', 'system.read'),
  ('billing', 'ticket.read'),
  ('billing', 'billing.read'),
  ('billing', 'refund.approve'),
  -- readonly: 閲覧のみ
  ('readonly', 'dashboard.read'),
  ('readonly', 'audit.read'),
  ('readonly', 'system.read'),
  ('readonly', 'faq.read'),
  ('readonly', 'ticket.read'),
  ('readonly', 'notification.read'),
  ('readonly', 'incident.read'),
  ('readonly', 'billing.read'),
  ('readonly', 'ai.read'),
  ('readonly', 'release.read')
on conflict (role, permission_key) do nothing;

-- ------------------------------------------------------------
-- 3. AAL / Permission 判定ヘルパー
--
-- 判定はすべて auth.uid() / auth.jwt() から行い、
-- クライアントから user_id や role を受け取らない（§8.4）。
-- ------------------------------------------------------------

-- 現在のセッションの AAL（'aal1' / 'aal2' / 'unknown'）。
create or replace function public.current_admin_aal()
returns text
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(nullif(auth.jwt() ->> 'aal', ''), 'unknown');
$$;

revoke all on function public.current_admin_aal() from public, anon;
grant execute on function public.current_admin_aal() to authenticated;
grant execute on function public.current_admin_aal() to service_role;

-- 指定 Permission を「今のセッションで」行使できるか。
-- 管理者であること・有効であること・Role に権限があること・AAL2 であること。
create or replace function public.has_admin_permission(p_permission_key text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.admin_users au
    join public.admin_role_permissions rp on rp.role = au.role
    where au.user_id = auth.uid()
      and au.is_active
      and rp.permission_key = p_permission_key
  )
  and coalesce(nullif(auth.jwt() ->> 'aal', ''), 'unknown') = 'aal2';
$$;

revoke all on function public.has_admin_permission(text) from public, anon;
grant execute on function public.has_admin_permission(text) to authenticated;
grant execute on function public.has_admin_permission(text) to service_role;

-- Ops のログイン直後に呼ぶ管理者コンテキスト。
-- 管理者でない / 無効化されている場合は 42501（PostgREST は 403 を返す）。
-- AAL1 の場合は「管理者だが権限は空・MFA 必須」を返す（MFA 登録導線のため）。
--
-- 返さないもの: JWT / service_role / MFA secret / メール / Provider secret。
create or replace function public.get_current_admin_context()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_admin public.admin_users%rowtype;
  v_aal text := coalesce(nullif(auth.jwt() ->> 'aal', ''), 'unknown');
begin
  if auth.uid() is null then
    raise exception 'not authenticated' using errcode = '42501';
  end if;

  select * into v_admin
  from public.admin_users
  where user_id = auth.uid();

  if not found or not v_admin.is_active then
    -- 管理者でない・無効化済みは同じ応答にする（存在有無を漏らさない）。
    raise exception 'admin access denied' using errcode = '42501';
  end if;

  return jsonb_build_object(
    'userId', v_admin.user_id,
    'displayName', v_admin.display_name,
    'role', v_admin.role,
    'isActive', v_admin.is_active,
    'aal', v_aal,
    'mfaRequired', v_aal is distinct from 'aal2',
    'permissions', case
      when v_aal = 'aal2' then coalesce((
        select jsonb_agg(rp.permission_key order by rp.permission_key)
        from public.admin_role_permissions rp
        where rp.role = v_admin.role
      ), '[]'::jsonb)
      else '[]'::jsonb
    end,
    'serverTime', to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
  );
end;
$$;

revoke all on function public.get_current_admin_context() from public, anon;
grant execute on function public.get_current_admin_context() to authenticated;
grant execute on function public.get_current_admin_context() to service_role;

-- ------------------------------------------------------------
-- 4. 監査ログ
-- ------------------------------------------------------------

-- 監査ログへ入れてはいけない文字列を SQL 側で拒否する。
-- （メールアドレス / JWT / Bearer Token / Supabase key の形）
create or replace function public.assert_no_sensitive_text(p_label text, p_value text)
returns void
language plpgsql
immutable
set search_path = public
as $$
begin
  if p_value is null then
    return;
  end if;
  if p_value ~* '[[:alnum:]._%+-]+@[[:alnum:].-]+\.[[:alpha:]]{2,}' then
    raise exception '% must not contain an email address', p_label
      using errcode = '22023';
  end if;
  if p_value ~ 'eyJ[[:alnum:]_-]{10,}' then
    raise exception '% must not contain a token', p_label
      using errcode = '22023';
  end if;
  if p_value ~* '(bearer[[:space:]]+[[:alnum:]._-]{10,}|service_role|sb_secret_)' then
    raise exception '% must not contain a credential', p_label
      using errcode = '22023';
  end if;
end;
$$;

revoke all on function public.assert_no_sensitive_text(text, text)
  from public, anon, authenticated;
grant execute on function public.assert_no_sensitive_text(text, text) to service_role;

create table if not exists public.admin_audit_logs (
  id uuid primary key default gen_random_uuid(),
  actor_user_id uuid not null references auth.users(id) on delete cascade,
  actor_role text not null,
  action text not null,
  target_type text,
  target_id text,
  request_id text,
  result text not null default 'success'
    check (result in ('success', 'failure', 'denied')),
  reason text,
  before_summary jsonb,
  after_summary jsonb,
  ip_hash text,
  user_agent_summary text,
  aal text not null default 'unknown',
  created_at timestamptz not null default now(),
  constraint admin_audit_logs_action_format
    check (action ~ '^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$'),
  constraint admin_audit_logs_reason_len
    check (reason is null or length(reason) <= 500),
  constraint admin_audit_logs_target_id_len
    check (target_id is null or length(target_id) <= 100),
  constraint admin_audit_logs_ua_len
    check (user_agent_summary is null or length(user_agent_summary) <= 120),
  constraint admin_audit_logs_ip_hash_format
    check (ip_hash is null or ip_hash ~ '^[0-9a-f]{8,64}$')
);

create index if not exists admin_audit_logs_created_idx
  on public.admin_audit_logs(created_at desc);
create index if not exists admin_audit_logs_actor_idx
  on public.admin_audit_logs(actor_user_id, created_at desc);
create index if not exists admin_audit_logs_action_idx
  on public.admin_audit_logs(action, created_at desc);
create index if not exists admin_audit_logs_result_idx
  on public.admin_audit_logs(result, created_at desc);

alter table public.admin_audit_logs enable row level security;

-- SELECT のみポリシーを作る。INSERT / UPDATE / DELETE のポリシーは作らない
-- ＝ authenticated からは security definer 関数経由でしか書けない。
drop policy if exists "admin_audit_logs_select" on public.admin_audit_logs;
create policy "admin_audit_logs_select" on public.admin_audit_logs
  for select to authenticated
  using (public.has_admin_permission('audit.read'));

revoke all on table public.admin_audit_logs from public, anon, authenticated;
grant select on table public.admin_audit_logs to authenticated;
grant select, insert on table public.admin_audit_logs to service_role;

-- 監査ログの記録（成功・失敗の両方を記録する）。
-- ip_hash は受け取らない（ブラウザからは正しく決められず、詐称できるため）。
-- 必要になった時点で Edge Function / service_role 側から入れる。
create or replace function public.log_admin_audit(
  p_action text,
  p_result text default 'success',
  p_target_type text default null,
  p_target_id text default null,
  p_reason text default null,
  p_before_summary jsonb default null,
  p_after_summary jsonb default null,
  p_request_id text default null,
  p_user_agent_summary text default null
) returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_admin public.admin_users%rowtype;
  v_id uuid;
begin
  if auth.uid() is null then
    raise exception 'not authenticated' using errcode = '42501';
  end if;

  select * into v_admin
  from public.admin_users
  where user_id = auth.uid();

  if not found or not v_admin.is_active then
    raise exception 'admin access denied' using errcode = '42501';
  end if;

  if coalesce(p_result, '') not in ('success', 'failure', 'denied') then
    raise exception 'invalid result' using errcode = '22023';
  end if;

  -- 秘密情報の混入を SQL 側で拒否する。
  perform public.assert_no_sensitive_text('reason', p_reason);
  perform public.assert_no_sensitive_text('target_id', p_target_id);
  perform public.assert_no_sensitive_text('user_agent_summary',
                                          p_user_agent_summary);
  perform public.assert_no_sensitive_text('before_summary',
                                          p_before_summary::text);
  perform public.assert_no_sensitive_text('after_summary',
                                          p_after_summary::text);

  insert into public.admin_audit_logs (
    actor_user_id, actor_role, action, target_type, target_id,
    request_id, result, reason, before_summary, after_summary,
    user_agent_summary, aal
  ) values (
    v_admin.user_id,
    v_admin.role,
    p_action,
    left(p_target_type, 60),
    left(p_target_id, 100),
    left(p_request_id, 60),
    p_result,
    left(p_reason, 500),
    p_before_summary,
    p_after_summary,
    left(p_user_agent_summary, 120),
    coalesce(nullif(auth.jwt() ->> 'aal', ''), 'unknown')
  )
  returning id into v_id;

  return v_id;
end;
$$;

revoke all on function public.log_admin_audit(
  text, text, text, text, text, jsonb, jsonb, text, text)
  from public, anon;
grant execute on function public.log_admin_audit(
  text, text, text, text, text, jsonb, jsonb, text, text) to authenticated;
grant execute on function public.log_admin_audit(
  text, text, text, text, text, jsonb, jsonb, text, text) to service_role;

-- ------------------------------------------------------------
-- 5. Ops ダッシュボード用の集計（実データのみ・PII なし）
-- ------------------------------------------------------------
create or replace function public.get_ops_dashboard_summary()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.has_admin_permission('dashboard.read') then
    raise exception 'permission denied' using errcode = '42501';
  end if;

  return jsonb_build_object(
    'adminCount', (select count(*) from public.admin_users),
    'activeAdminCount',
      (select count(*) from public.admin_users where is_active),
    'auditCount24h',
      (select count(*) from public.admin_audit_logs
       where created_at >= now() - interval '24 hours'),
    'auditFailureCount24h',
      (select count(*) from public.admin_audit_logs
       where created_at >= now() - interval '24 hours'
         and result in ('failure', 'denied')),
    'broadcastCount24h',
      (select count(*) from public.notification_broadcasts
       where created_at >= now() - interval '24 hours'),
    'pushBroadcastAvailable', to_jsonb(true),
    'generatedAt',
      to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
  );
end;
$$;

revoke all on function public.get_ops_dashboard_summary() from public, anon;
grant execute on function public.get_ops_dashboard_summary() to authenticated;
grant execute on function public.get_ops_dashboard_summary() to service_role;
