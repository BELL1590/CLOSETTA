-- =============================================================
-- CLOSETTA Phase OPS-3 : 問い合わせチケット（受付・管理・会話・内部メモ）
--
-- 監査で確認した最新番号 0031 の次として 0032 を採番した。
--
-- 方針:
--   1. Flutter からチケット管理テーブルを直接 SELECT / INSERT / UPDATE させない
--      （アプリは Edge Function のみ。Edge Function は service_role で RPC を呼ぶ）
--   2. Ops の閲覧は ticket.read、返信・内部メモは ticket.reply、
--      担当割当は ticket.assign、priority/spam/close は ticket.manage、
--      Macro 管理は ticket.macro.manage。すべて AAL2 必須
--   3. 管理テーブルに INSERT / UPDATE / DELETE のブラウザ用ポリシーを作らない
--   4. Guest Token は平文保存しない（sha-256 hash のみ）。
--      public_id だけでは閲覧できない
--   5. 内部メモは利用者向け API へ絶対に返さない
--   6. contact_email は通常 Ops へ全文を返さない（マスク表示のみ）
--   7. Optimistic Lock（expected_updated_at）で他管理者の更新を上書きしない
--   8. 監査ログに本文全文・メール全文・Token を保存しない
--
-- 冪等に書く。
-- =============================================================

-- ------------------------------------------------------------
-- 1. Permission の追加（0028 のカタログへ足す）
-- ------------------------------------------------------------
insert into public.admin_permissions (permission_key, description) values
  ('ticket.assign',         '問い合わせの担当割当（OPS-3）'),
  ('ticket.manage',         '問い合わせの優先度・Spam・クローズ（OPS-3）'),
  ('ticket.sensitive.read', '問い合わせの機微情報の閲覧（将来の本人確認・法務対応用）'),
  ('ticket.macro.manage',   '問い合わせ定型文の管理（OPS-3）')
on conflict (permission_key) do update
  set description = excluded.description;

-- Role 割当（実装指示書 §4 の推奨表）。
insert into public.admin_role_permissions (role, permission_key) values
  ('owner', 'ticket.assign'),
  ('owner', 'ticket.manage'),
  ('owner', 'ticket.sensitive.read'),
  ('owner', 'ticket.macro.manage'),
  ('operations_admin', 'ticket.assign'),
  ('operations_admin', 'ticket.manage'),
  ('operations_admin', 'ticket.macro.manage'),
  ('support', 'ticket.assign')
on conflict (role, permission_key) do nothing;

-- billing は「premium_billing カテゴリのみ閲覧」。
-- ticket.read は残したうえで、閲覧できるカテゴリを
-- ticket_category_scope() で機械的に絞る（曖昧な全件閲覧を与えない）。
-- readonly は ticket.read のみ（0028 のまま。返信・割当は持たない）。

-- ------------------------------------------------------------
-- 2. support_tickets
-- ------------------------------------------------------------
create table if not exists public.support_tickets (
  id uuid primary key default gen_random_uuid(),
  public_id text unique not null,
  user_id uuid references auth.users(id) on delete set null,
  contact_email text,
  contact_email_hash text,
  guest_access_token_hash text,
  installation_id uuid,
  category text not null,
  subject text not null,
  status text not null default 'new',
  priority text not null default 'normal',
  source text not null,
  platform text,
  app_version text,
  locale text not null default 'ja',
  assigned_admin_id uuid references auth.users(id) on delete set null,
  first_response_due_at timestamptz,
  resolution_due_at timestamptz,
  first_responded_at timestamptz,
  resolved_at timestamptz,
  closed_at timestamptz,
  last_user_message_at timestamptz,
  last_admin_message_at timestamptz,
  last_message_at timestamptz,
  unread_by_admin boolean not null default true,
  unread_by_user boolean not null default false,
  spam_score integer not null default 0,
  is_spam boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  -- public_id は連番だけにしない（推測されにくい形にする）。UUID は外部表示しない。
  constraint support_tickets_public_id_format
    check (public_id ~ '^CLST-[0-9]{8}-[0-9A-Z]{6}$'),
  constraint support_tickets_subject_len check (length(subject) between 1 and 120),
  constraint support_tickets_locale_check check (locale in ('ja')),
  constraint support_tickets_status_check
    check (status in ('new', 'open', 'waiting_for_user', 'waiting_for_support',
                      'resolved', 'closed', 'spam')),
  constraint support_tickets_priority_check
    check (priority in ('low', 'normal', 'high', 'urgent')),
  constraint support_tickets_category_check
    check (category in ('account_auth', 'item_registration', 'ai_features',
                        'notifications', 'premium_billing', 'bug',
                        'privacy_deletion', 'feedback', 'other')),
  constraint support_tickets_source_check
    check (source in ('app_authenticated', 'app_guest', 'email_import',
                      'ops_created')),
  constraint support_tickets_platform_check
    check (platform is null or platform in ('android', 'ios')),
  constraint support_tickets_app_version_format
    check (app_version is null or app_version ~ '^[0-9A-Za-z._+-]{1,20}$'),
  constraint support_tickets_email_format
    check (contact_email is null
           or contact_email ~ '^[^@\s]{1,64}@[^@\s]{1,190}\.[A-Za-z]{2,}$'),
  -- Guest チケットは Token hash が必須（public_id だけでは閲覧させない）。
  constraint support_tickets_guest_requires_token
    check (source <> 'app_guest' or guest_access_token_hash is not null),
  -- 認証済みチケットは user_id が必須。
  constraint support_tickets_authenticated_requires_user
    check (source <> 'app_authenticated' or user_id is not null)
);

create index if not exists support_tickets_status_idx
  on public.support_tickets(status, last_message_at desc);
create index if not exists support_tickets_assignee_idx
  on public.support_tickets(assigned_admin_id, status);
create index if not exists support_tickets_user_idx
  on public.support_tickets(user_id, created_at desc);
create index if not exists support_tickets_category_idx
  on public.support_tickets(category, status);
create index if not exists support_tickets_sla_idx
  on public.support_tickets(first_response_due_at)
  where first_responded_at is null;
create index if not exists support_tickets_installation_idx
  on public.support_tickets(installation_id, created_at desc);

drop trigger if exists set_support_tickets_updated_at on public.support_tickets;
create trigger set_support_tickets_updated_at
  before update on public.support_tickets
  for each row execute function public.set_updated_at();

-- ------------------------------------------------------------
-- 3. support_ticket_messages（利用者に見える会話。編集・削除しない）
-- ------------------------------------------------------------
create table if not exists public.support_ticket_messages (
  id uuid primary key default gen_random_uuid(),
  ticket_id uuid not null references public.support_tickets(id) on delete cascade,
  sender_type text not null,
  sender_user_id uuid references auth.users(id) on delete set null,
  sender_admin_id uuid references auth.users(id) on delete set null,
  body text not null,
  -- 利用者向け本文は plain text のみ。Markdown / HTML は解釈しない。
  body_format text not null default 'plain_text',
  is_visible_to_user boolean not null default true,
  client_message_id uuid,
  created_at timestamptz not null default now(),
  edited_at timestamptz,
  constraint support_ticket_messages_sender_check
    check (sender_type in ('user', 'admin', 'system')),
  constraint support_ticket_messages_format_check
    check (body_format in ('plain_text')),
  constraint support_ticket_messages_body_len
    check (length(body) between 1 and 5000)
);

-- 二重送信防止（同一チケット内で client_message_id は 1 回だけ）。
create unique index if not exists support_ticket_messages_client_idx
  on public.support_ticket_messages(ticket_id, client_message_id)
  where client_message_id is not null;

create index if not exists support_ticket_messages_ticket_idx
  on public.support_ticket_messages(ticket_id, created_at);

-- ------------------------------------------------------------
-- 4. support_ticket_internal_notes（利用者へ絶対に返さない）
-- ------------------------------------------------------------
create table if not exists public.support_ticket_internal_notes (
  id uuid primary key default gen_random_uuid(),
  ticket_id uuid not null references public.support_tickets(id) on delete cascade,
  author_admin_id uuid not null references auth.users(id) on delete cascade,
  body text not null,
  created_at timestamptz not null default now(),
  constraint support_ticket_internal_notes_body_len
    check (length(body) between 1 and 5000)
);

create index if not exists support_ticket_internal_notes_ticket_idx
  on public.support_ticket_internal_notes(ticket_id, created_at desc);

-- ------------------------------------------------------------
-- 5. support_ticket_events（履歴。metadata に本文・メール・Token を入れない）
-- ------------------------------------------------------------
create table if not exists public.support_ticket_events (
  id uuid primary key default gen_random_uuid(),
  ticket_id uuid not null references public.support_tickets(id) on delete cascade,
  event_type text not null,
  actor_type text not null,
  actor_user_id uuid references auth.users(id) on delete set null,
  actor_admin_id uuid references auth.users(id) on delete set null,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  constraint support_ticket_events_type_check
    check (event_type in ('ticket_created', 'user_replied', 'admin_replied',
                          'internal_note_added', 'status_changed',
                          'priority_changed', 'assigned', 'unassigned',
                          'label_added', 'label_removed', 'marked_spam',
                          'reopened', 'resolved', 'closed')),
  constraint support_ticket_events_actor_check
    check (actor_type in ('user', 'admin', 'system'))
);

create index if not exists support_ticket_events_ticket_idx
  on public.support_ticket_events(ticket_id, created_at);

-- ------------------------------------------------------------
-- 6. Label / Macro / Rate Limit
-- ------------------------------------------------------------
create table if not exists public.support_ticket_labels (
  id uuid primary key default gen_random_uuid(),
  label_key text unique not null,
  name text not null,
  description text,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint support_ticket_labels_key_format
    check (label_key ~ '^[a-z0-9][a-z0-9_-]{1,39}$'),
  constraint support_ticket_labels_name_len check (length(name) between 1 and 40)
);

insert into public.support_ticket_labels (label_key, name, description) values
  ('needs_investigation', '要調査',       '再現確認や原因調査が必要'),
  ('needs_user_reply',    '利用者待ち',   '利用者からの追加情報を待っている'),
  ('known_issue',         '既知の不具合', '既に把握している不具合'),
  ('billing_check',       '課金確認',     '課金・請求の確認が必要'),
  ('privacy_request',     'プライバシー', '個人情報・削除の依頼'),
  ('bug_report',          '不具合報告',   '不具合の報告'),
  ('feature_request',     '要望',         '機能の要望'),
  ('vip',                 '重要',         '優先して対応する')
on conflict (label_key) do update set name = excluded.name;

create table if not exists public.support_ticket_label_links (
  ticket_id uuid not null references public.support_tickets(id) on delete cascade,
  label_id uuid not null references public.support_ticket_labels(id) on delete cascade,
  created_by uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (ticket_id, label_id)
);

create table if not exists public.support_ticket_macros (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  category text,
  subject_template text,
  body_template text not null,
  is_active boolean not null default true,
  created_by uuid references auth.users(id) on delete set null,
  updated_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint support_ticket_macros_name_len check (length(name) between 1 and 60),
  constraint support_ticket_macros_body_len
    check (length(body_template) between 1 and 5000),
  constraint support_ticket_macros_category_check
    check (category is null
           or category in ('account_auth', 'item_registration', 'ai_features',
                           'notifications', 'premium_billing', 'bug',
                           'privacy_deletion', 'feedback', 'other'))
);

drop trigger if exists set_support_ticket_macros_updated_at
  on public.support_ticket_macros;
create trigger set_support_ticket_macros_updated_at
  before update on public.support_ticket_macros
  for each row execute function public.set_updated_at();

-- Spam / 連投対策のカウンタ（RPC 内で原子的に更新する）。
create table if not exists public.support_ticket_rate_limits (
  id uuid primary key default gen_random_uuid(),
  installation_id uuid,
  email_hash text,
  window_started_at timestamptz not null default now(),
  create_count integer not null default 0,
  message_count integer not null default 0,
  updated_at timestamptz not null default now()
);

create unique index if not exists support_ticket_rate_limits_installation_idx
  on public.support_ticket_rate_limits(installation_id)
  where installation_id is not null;
create unique index if not exists support_ticket_rate_limits_email_idx
  on public.support_ticket_rate_limits(email_hash)
  where email_hash is not null;

-- ------------------------------------------------------------
-- 7. RLS
--
-- Ops の閲覧だけ SELECT ポリシーを作る。
-- INSERT / UPDATE / DELETE のポリシーは作らない
-- ＝ authenticated からは security definer RPC 経由でしか書けない。
-- Flutter は Edge Function（service_role）だけを使う。
-- ------------------------------------------------------------
alter table public.support_tickets enable row level security;
alter table public.support_ticket_messages enable row level security;
alter table public.support_ticket_internal_notes enable row level security;
alter table public.support_ticket_events enable row level security;
alter table public.support_ticket_labels enable row level security;
alter table public.support_ticket_label_links enable row level security;
alter table public.support_ticket_macros enable row level security;
alter table public.support_ticket_rate_limits enable row level security;

-- 現在の管理者が閲覧できるカテゴリ。null なら制限なし。
-- billing ロールは premium_billing だけを閲覧できる（§4 の表）。
create or replace function public.ticket_category_scope()
returns text[]
language sql
stable
security definer
set search_path = public
as $$
  select case
    when (select role from public.admin_users where user_id = auth.uid())
         = 'billing'
      then array['premium_billing']
    else null
  end;
$$;

revoke all on function public.ticket_category_scope() from public, anon;
grant execute on function public.ticket_category_scope() to authenticated;
grant execute on function public.ticket_category_scope() to service_role;

-- カテゴリが現在の管理者の閲覧範囲に入るか。
create or replace function public.ticket_category_allowed(p_category text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.ticket_category_scope() is null
      or p_category = any(public.ticket_category_scope());
$$;

revoke all on function public.ticket_category_allowed(text) from public, anon;
grant execute on function public.ticket_category_allowed(text) to authenticated;
grant execute on function public.ticket_category_allowed(text) to service_role;

drop policy if exists "support_tickets_select_ops" on public.support_tickets;
create policy "support_tickets_select_ops" on public.support_tickets
  for select to authenticated
  using (
    public.has_admin_permission('ticket.read')
    and public.ticket_category_allowed(category)
  );

drop policy if exists "support_ticket_messages_select_ops"
  on public.support_ticket_messages;
create policy "support_ticket_messages_select_ops"
  on public.support_ticket_messages
  for select to authenticated
  using (
    public.has_admin_permission('ticket.read')
    and exists (
      select 1 from public.support_tickets t
      where t.id = ticket_id and public.ticket_category_allowed(t.category)
    )
  );

drop policy if exists "support_ticket_events_select_ops"
  on public.support_ticket_events;
create policy "support_ticket_events_select_ops"
  on public.support_ticket_events
  for select to authenticated
  using (
    public.has_admin_permission('ticket.read')
    and exists (
      select 1 from public.support_tickets t
      where t.id = ticket_id and public.ticket_category_allowed(t.category)
    )
  );

-- 内部メモは ticket.reply を持つ管理者だけが読める（利用者 API へは返らない）。
drop policy if exists "support_ticket_internal_notes_select_ops"
  on public.support_ticket_internal_notes;
create policy "support_ticket_internal_notes_select_ops"
  on public.support_ticket_internal_notes
  for select to authenticated
  using (
    public.has_admin_permission('ticket.reply')
    and exists (
      select 1 from public.support_tickets t
      where t.id = ticket_id and public.ticket_category_allowed(t.category)
    )
  );

drop policy if exists "support_ticket_labels_select_ops"
  on public.support_ticket_labels;
create policy "support_ticket_labels_select_ops" on public.support_ticket_labels
  for select to authenticated
  using (public.has_admin_permission('ticket.read'));

drop policy if exists "support_ticket_label_links_select_ops"
  on public.support_ticket_label_links;
create policy "support_ticket_label_links_select_ops"
  on public.support_ticket_label_links
  for select to authenticated
  using (
    public.has_admin_permission('ticket.read')
    and exists (
      select 1 from public.support_tickets t
      where t.id = ticket_id and public.ticket_category_allowed(t.category)
    )
  );

drop policy if exists "support_ticket_macros_select_ops"
  on public.support_ticket_macros;
create policy "support_ticket_macros_select_ops" on public.support_ticket_macros
  for select to authenticated
  using (public.has_admin_permission('ticket.reply'));

-- Rate Limit テーブルはポリシーを作らない（service_role のみ）。

revoke all on table public.support_tickets from public, anon, authenticated;
revoke all on table public.support_ticket_messages from public, anon, authenticated;
revoke all on table public.support_ticket_internal_notes
  from public, anon, authenticated;
revoke all on table public.support_ticket_events from public, anon, authenticated;
revoke all on table public.support_ticket_labels from public, anon, authenticated;
revoke all on table public.support_ticket_label_links
  from public, anon, authenticated;
revoke all on table public.support_ticket_macros from public, anon, authenticated;
revoke all on table public.support_ticket_rate_limits
  from public, anon, authenticated;

grant select on table public.support_tickets to authenticated;
grant select on table public.support_ticket_messages to authenticated;
grant select on table public.support_ticket_internal_notes to authenticated;
grant select on table public.support_ticket_events to authenticated;
grant select on table public.support_ticket_labels to authenticated;
grant select on table public.support_ticket_label_links to authenticated;
grant select on table public.support_ticket_macros to authenticated;

grant select, insert, update on table public.support_tickets to service_role;
grant select, insert on table public.support_ticket_messages to service_role;
grant select, insert on table public.support_ticket_internal_notes to service_role;
grant select, insert on table public.support_ticket_events to service_role;
grant select, insert, update, delete on table public.support_ticket_labels
  to service_role;
grant select, insert, delete on table public.support_ticket_label_links
  to service_role;
grant select, insert, update on table public.support_ticket_macros to service_role;
grant select, insert, update on table public.support_ticket_rate_limits
  to service_role;

-- ------------------------------------------------------------
-- 8. 共通ヘルパー
-- ------------------------------------------------------------

-- public_id の生成（CLST-YYYYMMDD-XXXXXX）。連番だけにしない。
create or replace function public.generate_ticket_public_id()
returns text
language plpgsql
volatile
set search_path = public
as $$
declare
  v_chars text := '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
  v_suffix text;
  v_candidate text;
  v_i integer;
begin
  for v_attempt in 1..10 loop
    v_suffix := '';
    for v_i in 1..6 loop
      v_suffix := v_suffix ||
        substr(v_chars, 1 + floor(random() * length(v_chars))::int, 1);
    end loop;
    v_candidate := 'CLST-' || to_char(now() at time zone 'utc', 'YYYYMMDD')
                   || '-' || v_suffix;
    if not exists (select 1 from public.support_tickets
                   where public_id = v_candidate) then
      return v_candidate;
    end if;
  end loop;
  raise exception 'failed to generate public_id' using errcode = '55000';
end;
$$;

revoke all on function public.generate_ticket_public_id()
  from public, anon, authenticated;
grant execute on function public.generate_ticket_public_id() to service_role;

-- メールのマスク表示（Ops へ全文を返さないため）。
create or replace function public.mask_contact_email(p_email text)
returns text
language sql
immutable
set search_path = public
as $$
  select case
    when p_email is null or position('@' in p_email) < 2 then null
    else substr(p_email, 1, 1) || '***@' ||
         split_part(p_email, '@', 2)
  end;
$$;

revoke all on function public.mask_contact_email(text) from public, anon;
grant execute on function public.mask_contact_email(text) to authenticated;
grant execute on function public.mask_contact_email(text) to service_role;

-- SLA 期限（営業時間計算は行わない・単純な経過時間）。
create or replace function public.ticket_sla_due(
  p_priority text,
  p_from timestamptz
) returns record
language sql
immutable
set search_path = public
as $$
  select
    p_from + case p_priority
      when 'urgent' then interval '2 hours'
      when 'high'   then interval '8 hours'
      when 'low'    then interval '72 hours'
      else interval '24 hours'
    end as first_response_due_at,
    p_from + case p_priority
      when 'urgent' then interval '24 hours'
      when 'high'   then interval '72 hours'
      when 'low'    then interval '14 days'
      else interval '7 days'
    end as resolution_due_at;
$$;

revoke all on function public.ticket_sla_due(text, timestamptz)
  from public, anon, authenticated;
grant execute on function public.ticket_sla_due(text, timestamptz) to service_role;

-- 許可された状態遷移（実装指示書 §10）。DB 側で固定する。
create or replace function public.ticket_status_transition_allowed(
  p_from text,
  p_to text
) returns boolean
language sql
immutable
set search_path = public
as $$
  select case p_from
    when 'new' then p_to in ('open', 'waiting_for_user', 'waiting_for_support',
                             'resolved', 'spam')
    when 'open' then p_to in ('waiting_for_user', 'waiting_for_support',
                              'resolved', 'closed', 'spam')
    when 'waiting_for_support' then p_to in ('waiting_for_user', 'resolved',
                                             'closed', 'spam')
    when 'waiting_for_user' then p_to in ('waiting_for_support', 'resolved',
                                          'closed', 'spam')
    when 'resolved' then p_to in ('waiting_for_support', 'closed')
    when 'closed' then p_to in ('waiting_for_support')
    when 'spam' then p_to in ('open')
    else false
  end;
$$;

revoke all on function public.ticket_status_transition_allowed(text, text)
  from public, anon;
grant execute on function public.ticket_status_transition_allowed(text, text)
  to authenticated;
grant execute on function public.ticket_status_transition_allowed(text, text)
  to service_role;

-- Permission 要求（AAL2 込み）。false なら 42501。
create or replace function public.ticket_require(p_permission_key text)
returns void
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.has_admin_permission(p_permission_key) then
    raise exception 'permission denied' using errcode = '42501';
  end if;
end;
$$;

revoke all on function public.ticket_require(text)
  from public, anon, authenticated;
grant execute on function public.ticket_require(text) to service_role;

-- 対象チケットが現在の管理者の閲覧範囲か確認する（billing のカテゴリ制限）。
create or replace function public.ticket_assert_scope(p_ticket_id uuid)
returns public.support_tickets
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_ticket public.support_tickets%rowtype;
begin
  select * into v_ticket from public.support_tickets where id = p_ticket_id;
  if not found then
    raise exception 'ticket not found' using errcode = 'P0002';
  end if;
  if not public.ticket_category_allowed(v_ticket.category) then
    raise exception 'permission denied' using errcode = '42501';
  end if;
  return v_ticket;
end;
$$;

revoke all on function public.ticket_assert_scope(uuid)
  from public, anon, authenticated;
grant execute on function public.ticket_assert_scope(uuid) to service_role;

-- ------------------------------------------------------------
-- 9. アプリ向け RPC（Edge Function から service_role で呼ぶ）
--
-- クライアントから user_id を受け取らない。Edge Function が JWT から取り出す。
-- ------------------------------------------------------------

-- Rate Limit（1時間3件 / 1日10件 を installation・email_hash 単位で）。
create or replace function public.check_ticket_rate_limit(
  p_installation_id uuid,
  p_email_hash text,
  p_kind text
) returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_window interval := interval '1 hour';
  v_hour_cap integer := case when p_kind = 'create' then 3 else 20 end;
  v_day_cap integer := case when p_kind = 'create' then 10 else 60 end;
  v_count integer;
begin
  -- 直近1時間・直近24時間の実績から判定する（テーブルは補助カウンタ）。
  if p_installation_id is not null then
    select count(*) into v_count from public.support_tickets
    where installation_id = p_installation_id and created_at >= now() - v_window;
    if p_kind = 'create' and v_count >= v_hour_cap then return false; end if;

    select count(*) into v_count from public.support_tickets
    where installation_id = p_installation_id
      and created_at >= now() - interval '24 hours';
    if p_kind = 'create' and v_count >= v_day_cap then return false; end if;
  end if;

  if p_email_hash is not null then
    select count(*) into v_count from public.support_tickets
    where contact_email_hash = p_email_hash
      and created_at >= now() - interval '24 hours';
    if p_kind = 'create' and v_count >= v_day_cap then return false; end if;
  end if;

  -- 補助カウンタを更新（監視・将来の調整用）。
  if p_installation_id is not null then
    insert into public.support_ticket_rate_limits (
      installation_id, window_started_at, create_count, message_count
    ) values (
      p_installation_id, now(),
      case when p_kind = 'create' then 1 else 0 end,
      case when p_kind = 'message' then 1 else 0 end
    )
    on conflict (installation_id) where installation_id is not null
    do update set
      create_count = case
        when public.support_ticket_rate_limits.window_started_at
             < now() - interval '24 hours' then
          case when p_kind = 'create' then 1 else 0 end
        else public.support_ticket_rate_limits.create_count
             + case when p_kind = 'create' then 1 else 0 end end,
      message_count = case
        when public.support_ticket_rate_limits.window_started_at
             < now() - interval '24 hours' then
          case when p_kind = 'message' then 1 else 0 end
        else public.support_ticket_rate_limits.message_count
             + case when p_kind = 'message' then 1 else 0 end end,
      window_started_at = case
        when public.support_ticket_rate_limits.window_started_at
             < now() - interval '24 hours' then now()
        else public.support_ticket_rate_limits.window_started_at end,
      updated_at = now();
  end if;

  return true;
end;
$$;

revoke all on function public.check_ticket_rate_limit(uuid, text, text)
  from public, anon, authenticated;
grant execute on function public.check_ticket_rate_limit(uuid, text, text)
  to service_role;

-- チケット作成。
-- p_user_id は Edge Function が JWT から決めた値（クライアント入力ではない）。
-- p_guest_token_hash は Edge Function が生成した Token の hash（平文は保存しない）。
create or replace function public.create_support_ticket(
  p_user_id uuid,
  p_contact_email text,
  p_contact_email_hash text,
  p_guest_token_hash text,
  p_installation_id uuid,
  p_category text,
  p_subject text,
  p_message text,
  p_platform text,
  p_app_version text,
  p_locale text,
  p_client_message_id uuid,
  p_source text,
  p_spam_score integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ticket public.support_tickets%rowtype;
  v_public_id text;
  v_due record;
begin
  if not public.check_ticket_rate_limit(
       p_installation_id, p_contact_email_hash, 'create') then
    raise exception 'TICKET_RATE_LIMITED' using errcode = '53400';
  end if;

  v_public_id := public.generate_ticket_public_id();
  select * into v_due from public.ticket_sla_due('normal', now())
    as x(first_response_due_at timestamptz, resolution_due_at timestamptz);

  insert into public.support_tickets (
    public_id, user_id, contact_email, contact_email_hash,
    guest_access_token_hash, installation_id, category, subject,
    status, priority, source, platform, app_version, locale,
    first_response_due_at, resolution_due_at,
    last_user_message_at, last_message_at, unread_by_admin, spam_score
  ) values (
    v_public_id, p_user_id, p_contact_email, p_contact_email_hash,
    p_guest_token_hash, p_installation_id, p_category, p_subject,
    'new', 'normal', p_source, p_platform, p_app_version,
    coalesce(nullif(p_locale, ''), 'ja'),
    v_due.first_response_due_at, v_due.resolution_due_at,
    now(), now(), true, coalesce(p_spam_score, 0)
  )
  returning * into v_ticket;

  insert into public.support_ticket_messages (
    ticket_id, sender_type, sender_user_id, body, client_message_id
  ) values (v_ticket.id, 'user', p_user_id, p_message, p_client_message_id);

  insert into public.support_ticket_events (
    ticket_id, event_type, actor_type, actor_user_id, metadata
  ) values (
    v_ticket.id, 'ticket_created',
    case when p_user_id is null then 'user' else 'user' end,
    p_user_id,
    jsonb_build_object('source', p_source, 'category', p_category)
  );

  return jsonb_build_object(
    'ticketId', v_ticket.id,
    'publicId', v_ticket.public_id,
    'status', v_ticket.status,
    'createdAt', to_char(v_ticket.created_at at time zone 'utc',
                         'YYYY-MM-DD"T"HH24:MI:SS"Z"')
  );
end;
$$;

revoke all on function public.create_support_ticket(
  uuid, text, text, text, uuid, text, text, text, text, text, text, uuid,
  text, integer) from public, anon, authenticated;
grant execute on function public.create_support_ticket(
  uuid, text, text, text, uuid, text, text, text, text, text, text, uuid,
  text, integer) to service_role;

-- 利用者向けのチケット概要（内部情報を含めない）。
create or replace function public.get_user_support_tickets(p_user_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(jsonb_agg(row_to_json(t) order by t."lastMessageAt" desc), '[]'::jsonb)
  from (
    select s.public_id as "publicId",
           s.subject,
           s.status,
           s.category,
           s.unread_by_user as "unread",
           to_char(s.last_message_at at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "lastMessageAt",
           to_char(s.created_at at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "createdAt"
    from public.support_tickets s
    where s.user_id = p_user_id and s.status <> 'spam'
    order by s.last_message_at desc
    limit 100
  ) t;
$$;

revoke all on function public.get_user_support_tickets(uuid)
  from public, anon, authenticated;
grant execute on function public.get_user_support_tickets(uuid) to service_role;

-- 会話スレッド。内部メモ・admin ID・spam score・Email・Token hash を返さない。
-- Guest は public_id + Token hash の一致が必須（public_id だけでは開けない）。
create or replace function public.get_support_ticket_thread(
  p_public_id text,
  p_user_id uuid,
  p_guest_token_hash text
) returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_ticket public.support_tickets%rowtype;
begin
  select * into v_ticket from public.support_tickets
  where public_id = p_public_id;
  if not found then
    raise exception 'ticket not found' using errcode = 'P0002';
  end if;

  if p_user_id is not null and v_ticket.user_id = p_user_id then
    null; -- 本人
  elsif p_guest_token_hash is not null
        and v_ticket.guest_access_token_hash is not null
        and v_ticket.guest_access_token_hash = p_guest_token_hash then
    null; -- Guest Token 一致
  else
    raise exception 'ticket access denied' using errcode = '42501';
  end if;

  return jsonb_build_object(
    'publicId', v_ticket.public_id,
    'subject', v_ticket.subject,
    'category', v_ticket.category,
    'status', v_ticket.status,
    'createdAt', to_char(v_ticket.created_at at time zone 'utc',
                         'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'lastMessageAt', to_char(v_ticket.last_message_at at time zone 'utc',
                             'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'messages', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', m.id,
        'senderType', m.sender_type,
        'body', m.body,
        'createdAt', to_char(m.created_at at time zone 'utc',
                             'YYYY-MM-DD"T"HH24:MI:SS"Z"')
      ) order by m.created_at)
      from public.support_ticket_messages m
      where m.ticket_id = v_ticket.id and m.is_visible_to_user
    ), '[]'::jsonb)
  );
end;
$$;

revoke all on function public.get_support_ticket_thread(text, uuid, text)
  from public, anon, authenticated;
grant execute on function public.get_support_ticket_thread(text, uuid, text)
  to service_role;

-- 利用者からの返信。closed / spam は拒否、resolved は返信で reopen。
create or replace function public.post_user_ticket_message(
  p_public_id text,
  p_user_id uuid,
  p_guest_token_hash text,
  p_body text,
  p_client_message_id uuid
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ticket public.support_tickets%rowtype;
  v_message_id uuid;
begin
  select * into v_ticket from public.support_tickets
  where public_id = p_public_id for update;
  if not found then
    raise exception 'ticket not found' using errcode = 'P0002';
  end if;

  if p_user_id is not null and v_ticket.user_id = p_user_id then
    null;
  elsif p_guest_token_hash is not null
        and v_ticket.guest_access_token_hash is not null
        and v_ticket.guest_access_token_hash = p_guest_token_hash then
    null;
  else
    raise exception 'ticket access denied' using errcode = '42501';
  end if;

  if v_ticket.status in ('closed', 'spam') then
    raise exception 'TICKET_ALREADY_CLOSED' using errcode = '22023';
  end if;

  if not public.check_ticket_rate_limit(
       v_ticket.installation_id, v_ticket.contact_email_hash, 'message') then
    raise exception 'TICKET_RATE_LIMITED' using errcode = '53400';
  end if;

  insert into public.support_ticket_messages (
    ticket_id, sender_type, sender_user_id, body, client_message_id
  ) values (v_ticket.id, 'user', p_user_id, p_body, p_client_message_id)
  on conflict (ticket_id, client_message_id)
    where client_message_id is not null do nothing
  returning id into v_message_id;

  if v_message_id is null then
    -- 冪等: 同じ client_message_id は 1 回だけ登録される。
    return jsonb_build_object('duplicate', true, 'status', v_ticket.status);
  end if;

  update public.support_tickets
  set status = 'waiting_for_support',
      last_user_message_at = now(),
      last_message_at = now(),
      unread_by_admin = true,
      unread_by_user = false,
      resolved_at = null
  where id = v_ticket.id;

  insert into public.support_ticket_events (
    ticket_id, event_type, actor_type, actor_user_id, metadata
  ) values (
    v_ticket.id,
    case when v_ticket.status = 'resolved' then 'reopened' else 'user_replied' end,
    'user', p_user_id,
    jsonb_build_object('fromStatus', v_ticket.status,
                       'toStatus', 'waiting_for_support')
  );

  return jsonb_build_object('duplicate', false, 'status', 'waiting_for_support');
end;
$$;

revoke all on function public.post_user_ticket_message(
  text, uuid, text, text, uuid) from public, anon, authenticated;
grant execute on function public.post_user_ticket_message(
  text, uuid, text, text, uuid) to service_role;

-- 利用者が自分のチケットを閉じる（closed のみ。reopen は返信で行う）。
create or replace function public.close_user_ticket(
  p_public_id text,
  p_user_id uuid,
  p_guest_token_hash text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ticket public.support_tickets%rowtype;
begin
  select * into v_ticket from public.support_tickets
  where public_id = p_public_id for update;
  if not found then
    raise exception 'ticket not found' using errcode = 'P0002';
  end if;

  if p_user_id is not null and v_ticket.user_id = p_user_id then
    null;
  elsif p_guest_token_hash is not null
        and v_ticket.guest_access_token_hash is not null
        and v_ticket.guest_access_token_hash = p_guest_token_hash then
    null;
  else
    raise exception 'ticket access denied' using errcode = '42501';
  end if;

  if v_ticket.status in ('closed', 'spam') then
    return jsonb_build_object('status', v_ticket.status, 'changed', false);
  end if;

  update public.support_tickets
  set status = 'closed', closed_at = now(), unread_by_admin = true
  where id = v_ticket.id;

  insert into public.support_ticket_events (
    ticket_id, event_type, actor_type, actor_user_id, metadata
  ) values (v_ticket.id, 'closed', 'user', p_user_id,
            jsonb_build_object('fromStatus', v_ticket.status));

  return jsonb_build_object('status', 'closed', 'changed', true);
end;
$$;

revoke all on function public.close_user_ticket(text, uuid, text)
  from public, anon, authenticated;
grant execute on function public.close_user_ticket(text, uuid, text)
  to service_role;

-- ------------------------------------------------------------
-- 10. Ops 管理 RPC
-- ------------------------------------------------------------
create or replace function public.get_ops_ticket_summary()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_scope text[] := public.ticket_category_scope();
begin
  perform public.ticket_require('ticket.read');

  return jsonb_build_object(
    'newCount', (select count(*) from public.support_tickets
      where status = 'new' and (v_scope is null or category = any(v_scope))),
    'waitingForSupportCount', (select count(*) from public.support_tickets
      where status = 'waiting_for_support'
        and (v_scope is null or category = any(v_scope))),
    'waitingForUserCount', (select count(*) from public.support_tickets
      where status = 'waiting_for_user'
        and (v_scope is null or category = any(v_scope))),
    'slaBreachedCount', (select count(*) from public.support_tickets
      where first_responded_at is null and first_response_due_at < now()
        and status not in ('closed', 'spam', 'resolved')
        and (v_scope is null or category = any(v_scope))),
    'urgentCount', (select count(*) from public.support_tickets
      where priority in ('urgent', 'high')
        and status not in ('closed', 'spam')
        and (v_scope is null or category = any(v_scope))),
    'unassignedCount', (select count(*) from public.support_tickets
      where assigned_admin_id is null and status not in ('closed', 'spam')
        and (v_scope is null or category = any(v_scope))),
    'createdTodayCount', (select count(*) from public.support_tickets
      where created_at >= date_trunc('day', now())
        and (v_scope is null or category = any(v_scope))),
    'firstRespondedTodayCount', (select count(*) from public.support_tickets
      where first_responded_at >= date_trunc('day', now())
        and (v_scope is null or category = any(v_scope))),
    'resolvedTodayCount', (select count(*) from public.support_tickets
      where resolved_at >= date_trunc('day', now())
        and (v_scope is null or category = any(v_scope))),
    'generatedAt', to_char(now() at time zone 'utc',
                           'YYYY-MM-DD"T"HH24:MI:SS"Z"')
  );
end;
$$;

revoke all on function public.get_ops_ticket_summary() from public, anon;
grant execute on function public.get_ops_ticket_summary() to authenticated;
grant execute on function public.get_ops_ticket_summary() to service_role;

-- チケット詳細（メールはマスク・内部メモは含めない）。
create or replace function public.get_ops_ticket_detail(p_ticket_id uuid)
returns jsonb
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

  return jsonb_build_object(
    'id', v_ticket.id,
    'publicId', v_ticket.public_id,
    'subject', v_ticket.subject,
    'category', v_ticket.category,
    'status', v_ticket.status,
    'priority', v_ticket.priority,
    'source', v_ticket.source,
    'platform', v_ticket.platform,
    'appVersion', v_ticket.app_version,
    'locale', v_ticket.locale,
    'assignedAdminId', v_ticket.assigned_admin_id,
    -- 全文は返さない（マスクのみ）。
    'contactEmailMasked', public.mask_contact_email(v_ticket.contact_email),
    'hasUser', v_ticket.user_id is not null,
    'unreadByAdmin', v_ticket.unread_by_admin,
    'isSpam', v_ticket.is_spam,
    'firstResponseDueAt', to_char(v_ticket.first_response_due_at at time zone 'utc',
                                  'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'resolutionDueAt', to_char(v_ticket.resolution_due_at at time zone 'utc',
                               'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'firstRespondedAt', to_char(v_ticket.first_responded_at at time zone 'utc',
                                'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'resolvedAt', to_char(v_ticket.resolved_at at time zone 'utc',
                          'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'closedAt', to_char(v_ticket.closed_at at time zone 'utc',
                        'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'lastMessageAt', to_char(v_ticket.last_message_at at time zone 'utc',
                             'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'createdAt', to_char(v_ticket.created_at at time zone 'utc',
                         'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    -- Optimistic Lock の基準値。
    'updatedAt', to_char(v_ticket.updated_at at time zone 'utc',
                         'YYYY-MM-DD"T"HH24:MI:SS.US"Z"'),
    'labelKeys', coalesce((
      select jsonb_agg(l.label_key order by l.label_key)
      from public.support_ticket_label_links k
      join public.support_ticket_labels l on l.id = k.label_id
      where k.ticket_id = v_ticket.id
    ), '[]'::jsonb)
  );
end;
$$;

revoke all on function public.get_ops_ticket_detail(uuid) from public, anon;
grant execute on function public.get_ops_ticket_detail(uuid) to authenticated;
grant execute on function public.get_ops_ticket_detail(uuid) to service_role;

-- Optimistic Lock 用の共通チェック。
create or replace function public.ticket_assert_version(
  p_ticket public.support_tickets,
  p_expected_updated_at timestamptz
) returns void
language plpgsql
immutable
set search_path = public
as $$
begin
  if p_expected_updated_at is null
     or p_ticket.updated_at is distinct from p_expected_updated_at then
    raise exception 'TICKET_VERSION_CONFLICT' using errcode = '40001';
  end if;
end;
$$;

revoke all on function public.ticket_assert_version(
  public.support_tickets, timestamptz) from public, anon, authenticated;
grant execute on function public.ticket_assert_version(
  public.support_tickets, timestamptz) to service_role;

-- 管理者返信。plain text のみ。監査には本文を入れない。
create or replace function public.post_ops_ticket_reply(
  p_ticket_id uuid,
  p_body text,
  p_client_message_id uuid,
  p_expected_updated_at timestamptz
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ticket public.support_tickets%rowtype;
  v_message_id uuid;
  v_first boolean;
begin
  perform public.ticket_require('ticket.reply');
  v_ticket := public.ticket_assert_scope(p_ticket_id);
  perform public.ticket_assert_version(v_ticket, p_expected_updated_at);

  if v_ticket.status = 'spam' then
    raise exception 'TICKET_INVALID_STATUS' using errcode = '22023';
  end if;

  insert into public.support_ticket_messages (
    ticket_id, sender_type, sender_admin_id, body, client_message_id
  ) values (v_ticket.id, 'admin', auth.uid(), p_body, p_client_message_id)
  on conflict (ticket_id, client_message_id)
    where client_message_id is not null do nothing
  returning id into v_message_id;

  if v_message_id is null then
    return jsonb_build_object('duplicate', true, 'status', v_ticket.status);
  end if;

  v_first := v_ticket.first_responded_at is null;

  update public.support_tickets
  set status = 'waiting_for_user',
      first_responded_at = coalesce(first_responded_at, now()),
      last_admin_message_at = now(),
      last_message_at = now(),
      unread_by_admin = false,
      unread_by_user = true
  where id = v_ticket.id;

  insert into public.support_ticket_events (
    ticket_id, event_type, actor_type, actor_admin_id, metadata
  ) values (v_ticket.id, 'admin_replied', 'admin', auth.uid(),
            jsonb_build_object('fromStatus', v_ticket.status,
                               'toStatus', 'waiting_for_user',
                               'firstResponse', v_first));

  -- 監査ログ: 本文は入れず、public_id と状態遷移だけを記録する。
  perform public.log_admin_audit(
    'ticket.replied', 'success', 'support_tickets', v_ticket.public_id,
    null, null,
    jsonb_build_object('fromStatus', v_ticket.status,
                       'toStatus', 'waiting_for_user',
                       'firstResponse', v_first,
                       'bodyLength', length(p_body)),
    null, null);

  return jsonb_build_object('duplicate', false, 'status', 'waiting_for_user');
end;
$$;

revoke all on function public.post_ops_ticket_reply(uuid, text, uuid, timestamptz)
  from public, anon;
grant execute on function public.post_ops_ticket_reply(uuid, text, uuid, timestamptz)
  to authenticated;
grant execute on function public.post_ops_ticket_reply(uuid, text, uuid, timestamptz)
  to service_role;

-- 内部メモ（利用者へ返さない）。
create or replace function public.add_ops_ticket_internal_note(
  p_ticket_id uuid,
  p_body text
) returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ticket public.support_tickets%rowtype;
  v_id uuid;
begin
  perform public.ticket_require('ticket.reply');
  v_ticket := public.ticket_assert_scope(p_ticket_id);

  insert into public.support_ticket_internal_notes (
    ticket_id, author_admin_id, body
  ) values (v_ticket.id, auth.uid(), p_body)
  returning id into v_id;

  insert into public.support_ticket_events (
    ticket_id, event_type, actor_type, actor_admin_id, metadata
  ) values (v_ticket.id, 'internal_note_added', 'admin', auth.uid(),
            jsonb_build_object('bodyLength', length(p_body)));

  perform public.log_admin_audit(
    'ticket.internal_note_added', 'success', 'support_tickets',
    v_ticket.public_id, null, null,
    jsonb_build_object('bodyLength', length(p_body)), null, null);

  return v_id;
end;
$$;

revoke all on function public.add_ops_ticket_internal_note(uuid, text)
  from public, anon;
grant execute on function public.add_ops_ticket_internal_note(uuid, text)
  to authenticated;
grant execute on function public.add_ops_ticket_internal_note(uuid, text)
  to service_role;

-- status 変更（許可された遷移のみ）。close / reopen は ticket.manage。
create or replace function public.update_ops_ticket_status(
  p_ticket_id uuid,
  p_status text,
  p_expected_updated_at timestamptz
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ticket public.support_tickets%rowtype;
begin
  perform public.ticket_require('ticket.reply');
  v_ticket := public.ticket_assert_scope(p_ticket_id);
  perform public.ticket_assert_version(v_ticket, p_expected_updated_at);

  -- クローズ・再オープン・spam 解除は ticket.manage を要求する。
  if p_status in ('closed', 'spam')
     or v_ticket.status in ('closed', 'spam') then
    perform public.ticket_require('ticket.manage');
  end if;

  if not public.ticket_status_transition_allowed(v_ticket.status, p_status) then
    raise exception 'TICKET_INVALID_STATUS' using errcode = '22023';
  end if;

  update public.support_tickets
  set status = p_status,
      resolved_at = case when p_status = 'resolved' then now()
                         when p_status in ('waiting_for_support') then null
                         else resolved_at end,
      closed_at = case when p_status = 'closed' then now() else closed_at end,
      is_spam = (p_status = 'spam')
  where id = v_ticket.id;

  insert into public.support_ticket_events (
    ticket_id, event_type, actor_type, actor_admin_id, metadata
  ) values (
    v_ticket.id,
    case p_status
      when 'resolved' then 'resolved'
      when 'closed' then 'closed'
      when 'spam' then 'marked_spam'
      else case when v_ticket.status in ('closed', 'spam') then 'reopened'
                else 'status_changed' end
    end,
    'admin', auth.uid(),
    jsonb_build_object('fromStatus', v_ticket.status, 'toStatus', p_status));

  perform public.log_admin_audit(
    case p_status
      when 'closed' then 'ticket.closed'
      when 'spam' then 'ticket.marked_spam'
      else case when v_ticket.status in ('closed', 'spam') then 'ticket.reopened'
                else 'ticket.status_changed' end
    end,
    'success', 'support_tickets', v_ticket.public_id, null, null,
    jsonb_build_object('fromStatus', v_ticket.status, 'toStatus', p_status),
    null, null);

  return jsonb_build_object('status', p_status);
end;
$$;

revoke all on function public.update_ops_ticket_status(uuid, text, timestamptz)
  from public, anon;
grant execute on function public.update_ops_ticket_status(uuid, text, timestamptz)
  to authenticated;
grant execute on function public.update_ops_ticket_status(uuid, text, timestamptz)
  to service_role;

-- priority 変更（ticket.manage）。SLA 期限を再計算する。
create or replace function public.update_ops_ticket_priority(
  p_ticket_id uuid,
  p_priority text,
  p_expected_updated_at timestamptz
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ticket public.support_tickets%rowtype;
  v_due record;
begin
  perform public.ticket_require('ticket.manage');
  v_ticket := public.ticket_assert_scope(p_ticket_id);
  perform public.ticket_assert_version(v_ticket, p_expected_updated_at);

  if p_priority not in ('low', 'normal', 'high', 'urgent') then
    raise exception 'TICKET_INVALID_STATUS' using errcode = '22023';
  end if;

  select * into v_due from public.ticket_sla_due(p_priority, v_ticket.created_at)
    as x(first_response_due_at timestamptz, resolution_due_at timestamptz);

  update public.support_tickets
  set priority = p_priority,
      first_response_due_at = v_due.first_response_due_at,
      resolution_due_at = v_due.resolution_due_at
  where id = v_ticket.id;

  insert into public.support_ticket_events (
    ticket_id, event_type, actor_type, actor_admin_id, metadata
  ) values (v_ticket.id, 'priority_changed', 'admin', auth.uid(),
            jsonb_build_object('from', v_ticket.priority, 'to', p_priority));

  perform public.log_admin_audit(
    'ticket.priority_changed', 'success', 'support_tickets',
    v_ticket.public_id, null, null,
    jsonb_build_object('from', v_ticket.priority, 'to', p_priority),
    null, null);

  return jsonb_build_object('priority', p_priority);
end;
$$;

revoke all on function public.update_ops_ticket_priority(uuid, text, timestamptz)
  from public, anon;
grant execute on function public.update_ops_ticket_priority(uuid, text, timestamptz)
  to authenticated;
grant execute on function public.update_ops_ticket_priority(uuid, text, timestamptz)
  to service_role;

-- 担当割当（ticket.assign）。有効な管理者のみ。
create or replace function public.assign_ops_ticket(
  p_ticket_id uuid,
  p_admin_id uuid,
  p_expected_updated_at timestamptz
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ticket public.support_tickets%rowtype;
begin
  perform public.ticket_require('ticket.assign');
  v_ticket := public.ticket_assert_scope(p_ticket_id);
  perform public.ticket_assert_version(v_ticket, p_expected_updated_at);

  if p_admin_id is not null
     and not exists (select 1 from public.admin_users
                     where user_id = p_admin_id and is_active) then
    raise exception 'assignee is not an active admin' using errcode = '22023';
  end if;

  update public.support_tickets
  set assigned_admin_id = p_admin_id
  where id = v_ticket.id;

  insert into public.support_ticket_events (
    ticket_id, event_type, actor_type, actor_admin_id, metadata
  ) values (
    v_ticket.id,
    case when p_admin_id is null then 'unassigned' else 'assigned' end,
    'admin', auth.uid(),
    jsonb_build_object('assigned', p_admin_id is not null));

  perform public.log_admin_audit(
    case when p_admin_id is null then 'ticket.unassigned' else 'ticket.assigned' end,
    'success', 'support_tickets', v_ticket.public_id, null, null,
    jsonb_build_object('assigned', p_admin_id is not null), null, null);

  return jsonb_build_object('assignedAdminId', p_admin_id);
end;
$$;

revoke all on function public.assign_ops_ticket(uuid, uuid, timestamptz)
  from public, anon;
grant execute on function public.assign_ops_ticket(uuid, uuid, timestamptz)
  to authenticated;
grant execute on function public.assign_ops_ticket(uuid, uuid, timestamptz)
  to service_role;

-- Label の一括設定（ticket.reply）。
create or replace function public.set_ops_ticket_labels(
  p_ticket_id uuid,
  p_label_keys text[],
  p_expected_updated_at timestamptz
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ticket public.support_tickets%rowtype;
  v_count integer;
begin
  perform public.ticket_require('ticket.reply');
  v_ticket := public.ticket_assert_scope(p_ticket_id);
  perform public.ticket_assert_version(v_ticket, p_expected_updated_at);

  delete from public.support_ticket_label_links where ticket_id = v_ticket.id;

  insert into public.support_ticket_label_links (ticket_id, label_id, created_by)
  select v_ticket.id, l.id, auth.uid()
  from public.support_ticket_labels l
  where l.label_key = any(coalesce(p_label_keys, '{}')) and l.is_active;

  get diagnostics v_count = row_count;

  -- updated_at を進めて Optimistic Lock の基準を更新する。
  update public.support_tickets set updated_at = now() where id = v_ticket.id;

  insert into public.support_ticket_events (
    ticket_id, event_type, actor_type, actor_admin_id, metadata
  ) values (v_ticket.id, 'label_added', 'admin', auth.uid(),
            jsonb_build_object('labelKeys', to_jsonb(coalesce(p_label_keys, '{}')),
                               'count', v_count));

  perform public.log_admin_audit(
    'ticket.labels_changed', 'success', 'support_tickets',
    v_ticket.public_id, null, null,
    jsonb_build_object('labelKeys', to_jsonb(coalesce(p_label_keys, '{}')),
                       'count', v_count),
    null, null);

  return jsonb_build_object('count', v_count);
end;
$$;

revoke all on function public.set_ops_ticket_labels(uuid, text[], timestamptz)
  from public, anon;
grant execute on function public.set_ops_ticket_labels(uuid, text[], timestamptz)
  to authenticated;
grant execute on function public.set_ops_ticket_labels(uuid, text[], timestamptz)
  to service_role;

-- Macro の保存（ticket.macro.manage）。
create or replace function public.save_ops_ticket_macro(
  p_macro_id uuid,
  p_name text,
  p_category text,
  p_subject_template text,
  p_body_template text,
  p_is_active boolean
) returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
begin
  perform public.ticket_require('ticket.macro.manage');

  if p_macro_id is null then
    insert into public.support_ticket_macros (
      name, category, subject_template, body_template, is_active,
      created_by, updated_by
    ) values (
      p_name, nullif(p_category, ''), nullif(p_subject_template, ''),
      p_body_template, coalesce(p_is_active, true), auth.uid(), auth.uid()
    ) returning id into v_id;

    perform public.log_admin_audit(
      'ticket.macro_created', 'success', 'support_ticket_macros',
      v_id::text, null, null, jsonb_build_object('name', p_name), null, null);
  else
    update public.support_ticket_macros
    set name = p_name,
        category = nullif(p_category, ''),
        subject_template = nullif(p_subject_template, ''),
        body_template = p_body_template,
        is_active = coalesce(p_is_active, is_active),
        updated_by = auth.uid()
    where id = p_macro_id
    returning id into v_id;
    if v_id is null then
      raise exception 'macro not found' using errcode = 'P0002';
    end if;

    perform public.log_admin_audit(
      'ticket.macro_updated', 'success', 'support_ticket_macros',
      v_id::text, null, null, jsonb_build_object('name', p_name), null, null);
  end if;

  return v_id;
end;
$$;

revoke all on function public.save_ops_ticket_macro(
  uuid, text, text, text, text, boolean) from public, anon;
grant execute on function public.save_ops_ticket_macro(
  uuid, text, text, text, text, boolean) to authenticated;
grant execute on function public.save_ops_ticket_macro(
  uuid, text, text, text, text, boolean) to service_role;
