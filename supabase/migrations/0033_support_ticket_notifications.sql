-- =============================================================
-- CLOSETTA Phase OPS-3.1 : 問い合わせ未読管理・返信通知 Outbox
--
-- 監査で確認した最新番号 0032 の次として 0033 を採番した。
-- **0032 は書き換えない**（関数の create or replace のみ行う）。
--
-- 方針:
--   1. 未読は「利用者 / Guest / 運営」で分離し、read state で管理する
--   2. 内部メモは未読件数に含めない
--   3. Ops 返信では通知を送らず、**同一 Transaction で Outbox 行だけ作る**
--   4. Outbox は dedupe_key で冪等。Ticket・Message・Channel から決まる
--   5. Outbox に本文・Push Token・Guest Token・JWT・メールを保存しない
--   6. Guest は通知経路が無いため skipped にする（sent にしない）
--   7. Worker は notification_jobs へ support_reply を投入するだけ。
--      Push を直接送らない。route は固定の /support/tickets
--   8. 通知の失敗で Ticket 返信自体を失敗させない
--   9. 管理テーブルに INSERT / UPDATE / DELETE のブラウザ用ポリシーを作らない
--
-- 冪等に書く。
-- =============================================================

-- ------------------------------------------------------------
-- 1. support_ticket_read_states（未読基準）
-- ------------------------------------------------------------
create table if not exists public.support_ticket_read_states (
  id uuid primary key default gen_random_uuid(),
  ticket_id uuid not null
    references public.support_tickets(id) on delete cascade,
  viewer_type text not null,
  viewer_user_id uuid references auth.users(id) on delete cascade,
  viewer_installation_id uuid,
  last_read_message_id uuid
    references public.support_ticket_messages(id) on delete set null,
  last_read_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  constraint support_ticket_read_states_viewer_check
    check (viewer_type in ('user', 'guest', 'admin')),
  -- user / admin は user_id 必須、guest は installation_id 必須。
  constraint support_ticket_read_states_user_requires_id
    check (viewer_type <> 'user' or viewer_user_id is not null),
  constraint support_ticket_read_states_admin_requires_id
    check (viewer_type <> 'admin' or viewer_user_id is not null),
  constraint support_ticket_read_states_guest_requires_installation
    check (viewer_type <> 'guest' or viewer_installation_id is not null)
);

-- 同一 Ticket・同一 Viewer は 1 行だけ。
create unique index if not exists support_ticket_read_states_user_key
  on public.support_ticket_read_states(ticket_id, viewer_type, viewer_user_id)
  where viewer_user_id is not null;
create unique index if not exists support_ticket_read_states_guest_key
  on public.support_ticket_read_states(ticket_id, viewer_installation_id)
  where viewer_type = 'guest';
create index if not exists support_ticket_read_states_ticket_idx
  on public.support_ticket_read_states(ticket_id);

drop trigger if exists set_support_ticket_read_states_updated_at
  on public.support_ticket_read_states;
create trigger set_support_ticket_read_states_updated_at
  before update on public.support_ticket_read_states
  for each row execute function public.set_updated_at();

-- ------------------------------------------------------------
-- 2. support_ticket_notification_outbox
--
-- **保存しないもの**: 返信本文 / Push Token / Guest Token / JWT / メール全文。
-- 保存するのは「誰に・どの経路で・どの Message について通知するか」だけ。
-- ------------------------------------------------------------
create table if not exists public.support_ticket_notification_outbox (
  id uuid primary key default gen_random_uuid(),
  ticket_id uuid not null
    references public.support_tickets(id) on delete cascade,
  message_id uuid not null
    references public.support_ticket_messages(id) on delete cascade,
  recipient_user_id uuid references auth.users(id) on delete set null,
  recipient_kind text not null,
  channel text not null,
  notification_type text not null,
  -- Ticket + Message + Channel から決まる。同一返信の二重通知を防ぐ。
  dedupe_key text unique not null,
  status text not null default 'pending',
  attempt_count integer not null default 0,
  next_attempt_at timestamptz,
  claimed_at timestamptz,
  sent_at timestamptz,
  failed_at timestamptz,
  skipped_at timestamptz,
  error_code text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  constraint support_ticket_outbox_recipient_check
    check (recipient_kind in ('authenticated_user', 'guest')),
  constraint support_ticket_outbox_channel_check
    check (channel in ('push', 'email_pending', 'none')),
  constraint support_ticket_outbox_type_check
    check (notification_type in ('support_reply')),
  constraint support_ticket_outbox_status_check
    check (status in ('pending', 'processing', 'sent', 'retry', 'failed',
                      'skipped', 'cancelled')),
  -- 認証済み利用者だけが recipient_user_id を持つ。
  constraint support_ticket_outbox_user_requires_id
    check (recipient_kind <> 'authenticated_user'
           or recipient_user_id is not null),
  constraint support_ticket_outbox_guest_has_no_user
    check (recipient_kind <> 'guest' or recipient_user_id is null),
  -- error_code は短い固定コードのみ（例外全文を入れない）。
  constraint support_ticket_outbox_error_code_format
    check (error_code is null or error_code ~ '^[A-Z][A-Z0-9_]{0,39}$')
);

create index if not exists support_ticket_outbox_pending_idx
  on public.support_ticket_notification_outbox(next_attempt_at)
  where status in ('pending', 'retry');
create index if not exists support_ticket_outbox_ticket_idx
  on public.support_ticket_notification_outbox(ticket_id, created_at desc);

drop trigger if exists set_support_ticket_outbox_updated_at
  on public.support_ticket_notification_outbox;
create trigger set_support_ticket_outbox_updated_at
  before update on public.support_ticket_notification_outbox
  for each row execute function public.set_updated_at();

-- ------------------------------------------------------------
-- 3. RLS
--
-- どちらのテーブルも **ブラウザから読めない**（ポリシーを作らない）。
-- Ops は集計 RPC 経由でのみ状態を見る。
-- ------------------------------------------------------------
alter table public.support_ticket_read_states enable row level security;
alter table public.support_ticket_notification_outbox
  enable row level security;

revoke all on table public.support_ticket_read_states
  from public, anon, authenticated;
revoke all on table public.support_ticket_notification_outbox
  from public, anon, authenticated;

grant select, insert, update on table public.support_ticket_read_states
  to service_role;
grant select, insert, update
  on table public.support_ticket_notification_outbox to service_role;

-- ------------------------------------------------------------
-- 4. 既存テーブルの拡張
-- ------------------------------------------------------------

-- 4.1 notification_settings: サポート返信通知（既定 ON）。
alter table public.notification_settings
  add column if not exists support_reply_enabled boolean not null default true;

-- 4.2 notification_jobs: support_reply 種別を許可する。
alter table public.notification_jobs
  drop constraint if exists notification_jobs_notification_type_check;
alter table public.notification_jobs
  add constraint notification_jobs_notification_type_check
  check (notification_type in
    ('daily_outfit_reminder', 'wear_log_reminder', 'admin_broadcast',
     'support_reply'));

-- 4.3 support_ticket_events: 通知系のイベントを許可する。
--
-- Worker（service_role）には auth.uid() が無く、admin_audit_logs は
-- actor_user_id が not null のため、送信結果はここへ記録する。
-- （0028 のスキーマを弱めない）
alter table public.support_ticket_events
  drop constraint if exists support_ticket_events_type_check;
alter table public.support_ticket_events
  add constraint support_ticket_events_type_check
  check (event_type in ('ticket_created', 'user_replied', 'admin_replied',
                        'internal_note_added', 'status_changed',
                        'priority_changed', 'assigned', 'unassigned',
                        'label_added', 'label_removed', 'marked_spam',
                        'reopened', 'resolved', 'closed',
                        'notification_queued', 'notification_sent',
                        'notification_failed', 'notification_skipped'));

-- ------------------------------------------------------------
-- 5. 未読件数の共通ロジック
--
-- 利用者未読: sender_type = 'admin' かつ last_read_at より後
-- 運営未読  : sender_type = 'user'  かつ last_read_at より後
-- **内部メモは別テーブルのため、そもそも含まれない。**
-- ------------------------------------------------------------
create or replace function public.support_ticket_unread_count(
  p_ticket_id uuid,
  p_viewer_type text,
  p_viewer_user_id uuid,
  p_viewer_installation_id uuid
) returns integer
language sql
stable
security definer
set search_path = public
as $$
  select count(*)::integer
  from public.support_ticket_messages m
  where m.ticket_id = p_ticket_id
    and m.is_visible_to_user
    and m.sender_type = case when p_viewer_type = 'admin'
                             then 'user' else 'admin' end
    and m.created_at > coalesce((
      select r.last_read_at
      from public.support_ticket_read_states r
      where r.ticket_id = p_ticket_id
        and r.viewer_type = p_viewer_type
        and (p_viewer_user_id is null
             or r.viewer_user_id = p_viewer_user_id)
        and (p_viewer_installation_id is null
             or r.viewer_installation_id = p_viewer_installation_id)
      limit 1
    ), 'epoch'::timestamptz);
$$;

revoke all on function public.support_ticket_unread_count(
  uuid, text, uuid, uuid) from public, anon;
grant execute on function public.support_ticket_unread_count(
  uuid, text, uuid, uuid) to authenticated;
grant execute on function public.support_ticket_unread_count(
  uuid, text, uuid, uuid) to service_role;

-- 既読化の共通処理（アクセス権の確認は呼び出し側で済ませておく）。
create or replace function public.support_ticket_apply_read_state(
  p_ticket_id uuid,
  p_viewer_type text,
  p_viewer_user_id uuid,
  p_viewer_installation_id uuid,
  p_last_read_message_id uuid
) returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_existing uuid;
  v_message_at timestamptz;
begin
  -- 指定 Message がこの Ticket のものか確認する（他 Ticket の ID を弾く）。
  if p_last_read_message_id is not null then
    select m.created_at into v_message_at
    from public.support_ticket_messages m
    where m.id = p_last_read_message_id and m.ticket_id = p_ticket_id;
    if not found then
      raise exception 'TICKET_BAD_REQUEST' using errcode = '22023';
    end if;
  end if;

  select r.id into v_existing
  from public.support_ticket_read_states r
  where r.ticket_id = p_ticket_id
    and r.viewer_type = p_viewer_type
    and r.viewer_user_id is not distinct from p_viewer_user_id
    and r.viewer_installation_id is not distinct from p_viewer_installation_id
  limit 1;

  if v_existing is null then
    insert into public.support_ticket_read_states (
      ticket_id, viewer_type, viewer_user_id, viewer_installation_id,
      last_read_message_id, last_read_at
    ) values (
      p_ticket_id, p_viewer_type, p_viewer_user_id, p_viewer_installation_id,
      p_last_read_message_id, coalesce(v_message_at, now())
    );
  else
    update public.support_ticket_read_states
    set last_read_message_id =
          coalesce(p_last_read_message_id, last_read_message_id),
        -- 既読位置は巻き戻さない。
        last_read_at = greatest(last_read_at, coalesce(v_message_at, now()))
    where id = v_existing;
  end if;
end;
$$;

revoke all on function public.support_ticket_apply_read_state(
  uuid, text, uuid, uuid, uuid) from public, anon, authenticated;
grant execute on function public.support_ticket_apply_read_state(
  uuid, text, uuid, uuid, uuid) to service_role;

-- ------------------------------------------------------------
-- 6. 利用者向け RPC（既読化・未読集計）
-- ------------------------------------------------------------

-- Ticket へのアクセス権を確認して Ticket 行を返す共通処理。
create or replace function public.support_ticket_assert_viewer(
  p_public_id text,
  p_user_id uuid,
  p_guest_token_hash text
) returns public.support_tickets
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
    return v_ticket;
  elsif p_guest_token_hash is not null
        and v_ticket.guest_access_token_hash is not null
        and v_ticket.guest_access_token_hash = p_guest_token_hash then
    return v_ticket;
  end if;

  -- 「存在しない」と「権限が無い」を区別しない。
  raise exception 'ticket access denied' using errcode = '42501';
end;
$$;

revoke all on function public.support_ticket_assert_viewer(text, uuid, text)
  from public, anon, authenticated;
grant execute on function public.support_ticket_assert_viewer(text, uuid, text)
  to service_role;

-- 既読化。Thread 表示に成功した後にだけ呼ぶ（画面を開く前に呼ばない）。
create or replace function public.mark_support_ticket_read(
  p_public_id text,
  p_user_id uuid,
  p_guest_token_hash text,
  p_installation_id uuid,
  p_last_read_message_id uuid
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ticket public.support_tickets%rowtype;
  v_viewer_type text;
  v_installation uuid;
begin
  v_ticket := public.support_ticket_assert_viewer(
    p_public_id, p_user_id, p_guest_token_hash);

  if p_user_id is not null and v_ticket.user_id = p_user_id then
    v_viewer_type := 'user';
    v_installation := null;
  else
    v_viewer_type := 'guest';
    -- Guest は Ticket 作成時の installation を基準にする
    -- （クライアント申告値をそのまま信用しない）。
    v_installation := coalesce(v_ticket.installation_id, p_installation_id);
    if v_installation is null then
      raise exception 'TICKET_BAD_REQUEST' using errcode = '22023';
    end if;
  end if;

  perform public.support_ticket_apply_read_state(
    v_ticket.id, v_viewer_type,
    case when v_viewer_type = 'user' then p_user_id else null end,
    v_installation, p_last_read_message_id);

  -- 利用者側の未読フラグを畳む（運営側の未読は変えない）。
  update public.support_tickets
  set unread_by_user = false
  where id = v_ticket.id and unread_by_user;

  return jsonb_build_object(
    'publicId', v_ticket.public_id,
    'unreadCount', public.support_ticket_unread_count(
      v_ticket.id, v_viewer_type,
      case when v_viewer_type = 'user' then p_user_id else null end,
      v_installation)
  );
end;
$$;

revoke all on function public.mark_support_ticket_read(
  text, uuid, text, uuid, uuid) from public, anon, authenticated;
grant execute on function public.mark_support_ticket_read(
  text, uuid, text, uuid, uuid) to service_role;

-- 認証済み利用者の未読サマリ。
create or replace function public.get_user_support_unread_summary(
  p_user_id uuid
) returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'totalUnread', coalesce(sum(c.unread), 0)::integer,
    'ticketCount', count(*) filter (where c.unread > 0)::integer
  )
  from (
    select public.support_ticket_unread_count(
             s.id, 'user', p_user_id, null) as unread
    from public.support_tickets s
    where s.user_id = p_user_id and s.status <> 'spam'
  ) c;
$$;

revoke all on function public.get_user_support_unread_summary(uuid)
  from public, anon, authenticated;
grant execute on function public.get_user_support_unread_summary(uuid)
  to service_role;

-- Guest 1 件分の未読件数（Token hash 一致が必須）。
create or replace function public.get_guest_ticket_unread_count(
  p_public_id text,
  p_guest_token_hash text
) returns integer
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_ticket public.support_tickets%rowtype;
begin
  v_ticket := public.support_ticket_assert_viewer(
    p_public_id, null, p_guest_token_hash);
  return public.support_ticket_unread_count(
    v_ticket.id, 'guest', null, v_ticket.installation_id);
end;
$$;

revoke all on function public.get_guest_ticket_unread_count(text, text)
  from public, anon, authenticated;
grant execute on function public.get_guest_ticket_unread_count(text, text)
  to service_role;

-- ------------------------------------------------------------
-- 7. 既存の利用者向け RPC を拡張（unreadCount / latestMessageId）
-- ------------------------------------------------------------
create or replace function public.get_user_support_tickets(p_user_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(
    jsonb_agg(row_to_json(t) order by t."lastMessageAt" desc), '[]'::jsonb)
  from (
    select s.public_id as "publicId",
           s.subject,
           s.status,
           s.category,
           s.unread_by_user as "unread",
           public.support_ticket_unread_count(
             s.id, 'user', p_user_id, null) as "unreadCount",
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

-- スレッド取得に unreadCount / latestMessageId を足す。
-- 返さないものは 0032 と同じ（内部メモ / admin ID / Email / Token hash）。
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
  v_viewer_type text;
  v_viewer_user uuid;
  v_installation uuid;
begin
  v_ticket := public.support_ticket_assert_viewer(
    p_public_id, p_user_id, p_guest_token_hash);

  if p_user_id is not null and v_ticket.user_id = p_user_id then
    v_viewer_type := 'user';
    v_viewer_user := p_user_id;
    v_installation := null;
  else
    v_viewer_type := 'guest';
    v_viewer_user := null;
    v_installation := v_ticket.installation_id;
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
    'unreadCount', public.support_ticket_unread_count(
      v_ticket.id, v_viewer_type, v_viewer_user, v_installation),
    'latestMessageId', (
      select m.id from public.support_ticket_messages m
      where m.ticket_id = v_ticket.id and m.is_visible_to_user
      order by m.created_at desc limit 1
    ),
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

-- ------------------------------------------------------------
-- 8. Outbox の作成（Ops 返信と同一 Transaction）
-- ------------------------------------------------------------

-- dedupe_key は Ticket + Message + Channel から決まる。
create or replace function public.support_notification_dedupe_key(
  p_ticket_id uuid,
  p_message_id uuid,
  p_channel text
) returns text
language sql
immutable
set search_path = public
as $$
  select 'support_reply:' || p_ticket_id::text || ':' ||
         p_message_id::text || ':' || p_channel;
$$;

revoke all on function public.support_notification_dedupe_key(uuid, uuid, text)
  from public, anon;
grant execute on function public.support_notification_dedupe_key(
  uuid, uuid, text) to authenticated;
grant execute on function public.support_notification_dedupe_key(
  uuid, uuid, text) to service_role;

-- 返信 1 件につき Outbox 行を 1 つだけ作る。
-- **本文・メール・Token は渡さない。** 通知の実送信はここでは行わない。
create or replace function public.enqueue_support_reply_notification(
  p_ticket public.support_tickets,
  p_message_id uuid
) returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_kind text;
  v_channel text;
  v_recipient uuid;
  v_key text;
begin
  if p_ticket.user_id is not null then
    v_kind := 'authenticated_user';
    v_channel := 'push';
    v_recipient := p_ticket.user_id;
  else
    -- Guest はアプリ内通知の経路が無い。メール通知は後続 Phase。
    v_kind := 'guest';
    v_channel := 'email_pending';
    v_recipient := null;
  end if;

  v_key := public.support_notification_dedupe_key(
    p_ticket.id, p_message_id, v_channel);

  insert into public.support_ticket_notification_outbox (
    ticket_id, message_id, recipient_user_id, recipient_kind, channel,
    notification_type, dedupe_key, status, next_attempt_at
  ) values (
    p_ticket.id, p_message_id, v_recipient, v_kind, v_channel,
    'support_reply', v_key, 'pending', now()
  )
  on conflict (dedupe_key) do nothing;

  insert into public.support_ticket_events (
    ticket_id, event_type, actor_type, metadata
  ) values (
    p_ticket.id, 'notification_queued', 'system',
    jsonb_build_object('channel', v_channel, 'recipientKind', v_kind)
  );

  return v_channel;
end;
$$;

revoke all on function public.enqueue_support_reply_notification(
  public.support_tickets, uuid) from public, anon, authenticated;
grant execute on function public.enqueue_support_reply_notification(
  public.support_tickets, uuid) to service_role;

-- ------------------------------------------------------------
-- 9. Ops 返信 RPC の差し替え（Outbox 作成を同一 Transaction に組み込む）
--
-- 処理順（指示書 §5）:
--   Permission → Optimistic Lock → Message INSERT → Event →
--   Outbox INSERT → Ticket 状態・SLA 更新 → Audit → COMMIT
-- ------------------------------------------------------------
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
  v_channel text;
begin
  -- 1. Permission / AAL2
  perform public.ticket_require('ticket.reply');
  v_ticket := public.ticket_assert_scope(p_ticket_id);
  -- 2. Optimistic Lock
  perform public.ticket_assert_version(v_ticket, p_expected_updated_at);

  if v_ticket.status = 'spam' then
    raise exception 'TICKET_INVALID_STATUS' using errcode = '22023';
  end if;

  -- 3. 返信 INSERT（冪等）
  insert into public.support_ticket_messages (
    ticket_id, sender_type, sender_admin_id, body, client_message_id
  ) values (v_ticket.id, 'admin', auth.uid(), p_body, p_client_message_id)
  on conflict (ticket_id, client_message_id)
    where client_message_id is not null do nothing
  returning id into v_message_id;

  if v_message_id is null then
    -- 二重送信。通知も作らない。
    return jsonb_build_object('duplicate', true, 'status', v_ticket.status,
                              'notificationChannel', null);
  end if;

  v_first := v_ticket.first_responded_at is null;

  -- 4. 履歴
  insert into public.support_ticket_events (
    ticket_id, event_type, actor_type, actor_admin_id, metadata
  ) values (v_ticket.id, 'admin_replied', 'admin', auth.uid(),
            jsonb_build_object('fromStatus', v_ticket.status,
                               'toStatus', 'waiting_for_user',
                               'firstResponse', v_first));

  -- 5. 通知 Outbox（送信はしない。同一 Transaction で行だけ作る）
  v_channel := public.enqueue_support_reply_notification(v_ticket, v_message_id);

  -- 6. Ticket 状態・SLA・未読
  update public.support_tickets
  set status = 'waiting_for_user',
      first_responded_at = coalesce(first_responded_at, now()),
      last_admin_message_at = now(),
      last_message_at = now(),
      unread_by_admin = false,
      unread_by_user = true
  where id = v_ticket.id;

  -- 運営側は「返信した時点で読んでいる」ため既読基準を進める。
  perform public.support_ticket_apply_read_state(
    v_ticket.id, 'admin', auth.uid(), null, v_message_id);

  -- 7. 監査ログ: 本文は入れず、public_id・状態遷移・文字数だけを記録する。
  perform public.log_admin_audit(
    'ticket.replied', 'success', 'support_tickets', v_ticket.public_id,
    null, null,
    jsonb_build_object('fromStatus', v_ticket.status,
                       'toStatus', 'waiting_for_user',
                       'firstResponse', v_first,
                       'bodyLength', length(p_body)),
    null, null);

  perform public.log_admin_audit(
    'ticket.notification_queued', 'success', 'support_tickets',
    v_ticket.public_id, null, null,
    jsonb_build_object('channel', v_channel),
    null, null);

  return jsonb_build_object('duplicate', false, 'status', 'waiting_for_user',
                            'notificationChannel', v_channel);
end;
$$;

revoke all on function public.post_ops_ticket_reply(uuid, text, uuid, timestamptz)
  from public, anon;
grant execute on function public.post_ops_ticket_reply(uuid, text, uuid, timestamptz)
  to authenticated;
grant execute on function public.post_ops_ticket_reply(uuid, text, uuid, timestamptz)
  to service_role;

-- ------------------------------------------------------------
-- 10. Outbox Worker 用 RPC
-- ------------------------------------------------------------

-- 送信対象を原子的に確保する（skip locked で二重処理を防ぐ）。
create or replace function public.claim_support_ticket_notification_outbox(
  p_limit integer
) returns setof public.support_ticket_notification_outbox
language plpgsql
security definer
set search_path = public
as $$
begin
  return query
  update public.support_ticket_notification_outbox o
  set status = 'processing',
      attempt_count = o.attempt_count + 1,
      claimed_at = now(),
      updated_at = now()
  where o.id in (
    select id from public.support_ticket_notification_outbox
    where status in ('pending', 'retry')
      and (next_attempt_at is null or next_attempt_at <= now())
    order by created_at
    limit greatest(1, least(coalesce(p_limit, 50), 200))
    for update skip locked
  )
  returning o.*;
end;
$$;

revoke all on function public.claim_support_ticket_notification_outbox(integer)
  from public, anon, authenticated;
grant execute on function public.claim_support_ticket_notification_outbox(integer)
  to service_role;

-- Retry 間隔（分）: 1 / 5 / 30 / 120。最大 4 回で failed。
create or replace function public.support_notification_backoff_minutes(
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

revoke all on function public.support_notification_backoff_minutes(integer)
  from public, anon;
grant execute on function public.support_notification_backoff_minutes(integer)
  to service_role;

-- 1 件の処理結果を確定する。
-- p_error_code は短い固定コードのみ（例外全文・Token・本文は渡さない）。
create or replace function public.complete_support_ticket_notification(
  p_outbox_id uuid,
  p_outcome text,
  p_error_code text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.support_ticket_notification_outbox%rowtype;
  v_status text;
  v_event text;
  v_max_attempts constant integer := 4;
begin
  if p_outcome not in ('sent', 'skipped', 'transient') then
    raise exception 'invalid outcome' using errcode = '22023';
  end if;
  if p_error_code is not null and p_error_code !~ '^[A-Z][A-Z0-9_]{0,39}$' then
    raise exception 'invalid error code' using errcode = '22023';
  end if;

  select * into v_row from public.support_ticket_notification_outbox
  where id = p_outbox_id for update;
  if not found then
    raise exception 'outbox row not found' using errcode = 'P0002';
  end if;

  if p_outcome = 'sent' then
    v_status := 'sent';
    v_event := 'notification_sent';
  elsif p_outcome = 'skipped' then
    v_status := 'skipped';
    v_event := 'notification_skipped';
  elsif v_row.attempt_count >= v_max_attempts then
    v_status := 'failed';
    v_event := 'notification_failed';
  else
    v_status := 'retry';
    v_event := null;
  end if;

  update public.support_ticket_notification_outbox
  set status = v_status,
      sent_at = case when v_status = 'sent' then now() else sent_at end,
      skipped_at = case when v_status = 'skipped' then now() else skipped_at end,
      failed_at = case when v_status = 'failed' then now() else failed_at end,
      next_attempt_at = case
        when v_status = 'retry'
        then now() + make_interval(mins =>
          public.support_notification_backoff_minutes(v_row.attempt_count))
        else null end,
      error_code = p_error_code
  where id = v_row.id;

  -- 終端のときだけ履歴を残す（retry ごとに履歴を増やさない）。
  if v_event is not null then
    insert into public.support_ticket_events (
      ticket_id, event_type, actor_type, metadata
    ) values (
      v_row.ticket_id, v_event, 'system',
      jsonb_build_object('channel', v_row.channel,
                         'attemptCount', v_row.attempt_count,
                         'errorCode', p_error_code)
    );
  end if;

  return jsonb_build_object('status', v_status);
end;
$$;

revoke all on function public.complete_support_ticket_notification(
  uuid, text, text) from public, anon, authenticated;
grant execute on function public.complete_support_ticket_notification(
  uuid, text, text) to service_role;

-- Worker から notification_jobs へ support_reply を投入する。
-- **返信本文は載せない。route は固定の /support/tickets。**
create or replace function public.enqueue_support_reply_push_job(
  p_outbox_id uuid
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.support_ticket_notification_outbox%rowtype;
  v_job_id uuid;
begin
  select * into v_row from public.support_ticket_notification_outbox
  where id = p_outbox_id;
  if not found then
    raise exception 'outbox row not found' using errcode = 'P0002';
  end if;

  if v_row.recipient_kind <> 'authenticated_user'
     or v_row.recipient_user_id is null then
    return jsonb_build_object('enqueued', false, 'reason', 'NOT_PUSHABLE');
  end if;

  insert into public.notification_jobs (
    user_id, notification_type, scheduled_for, dedupe_key,
    title, body, route, route_params, status
  ) values (
    v_row.recipient_user_id,
    'support_reply',
    now(),
    v_row.dedupe_key,
    'CLOSETTAサポートから返信があります',
    'お問い合わせへの返信をご確認ください',
    '/support/tickets',
    -- Ticket ID・件名・本文を載せない（Deep Link は固定 Route のみ）。
    '{}'::jsonb,
    'queued'
  )
  on conflict (dedupe_key) do nothing
  returning id into v_job_id;

  return jsonb_build_object('enqueued', v_job_id is not null,
                            'duplicate', v_job_id is null);
end;
$$;

revoke all on function public.enqueue_support_reply_push_job(uuid)
  from public, anon, authenticated;
grant execute on function public.enqueue_support_reply_push_job(uuid)
  to service_role;

-- ------------------------------------------------------------
-- 11. Ops 向けの参照 RPC（Outbox はブラウザから直接読めない）
-- ------------------------------------------------------------

-- 一覧行に添える未読・通知状態。Token・本文・メールは含めない。
create or replace function public.get_ops_ticket_notification_states(
  p_ticket_ids uuid[]
) returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  from (
    select s.id as "ticketId",
           public.support_ticket_unread_count(
             s.id, 'admin', auth.uid(), null) as "adminUnreadCount",
           s.user_id is not null as "hasUser",
           (select o.status
            from public.support_ticket_notification_outbox o
            where o.ticket_id = s.id
            order by o.created_at desc limit 1) as "notificationStatus",
           (select o.error_code
            from public.support_ticket_notification_outbox o
            where o.ticket_id = s.id
              and o.status in ('failed', 'skipped')
            order by o.created_at desc limit 1) as "lastFailureCode"
    from public.support_tickets s
    where s.id = any(p_ticket_ids)
      and public.has_admin_permission('ticket.read')
      and public.ticket_category_allowed(s.category)
  ) t;
$$;

revoke all on function public.get_ops_ticket_notification_states(uuid[])
  from public, anon;
grant execute on function public.get_ops_ticket_notification_states(uuid[])
  to authenticated;
grant execute on function public.get_ops_ticket_notification_states(uuid[])
  to service_role;

-- 詳細画面用の未読・通知状態。
create or replace function public.get_ops_ticket_notification_detail(
  p_ticket_id uuid
) returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_ticket public.support_tickets%rowtype;
  v_latest public.support_ticket_notification_outbox%rowtype;
begin
  perform public.ticket_require('ticket.read');
  v_ticket := public.ticket_assert_scope(p_ticket_id);

  select * into v_latest
  from public.support_ticket_notification_outbox
  where ticket_id = v_ticket.id
  order by created_at desc limit 1;

  return jsonb_build_object(
    'ticketId', v_ticket.id,
    'hasUser', v_ticket.user_id is not null,
    'adminUnreadCount', public.support_ticket_unread_count(
      v_ticket.id, 'admin', auth.uid(), null),
    'userUnreadCount', case
      when v_ticket.user_id is not null
      then public.support_ticket_unread_count(
        v_ticket.id, 'user', v_ticket.user_id, null)
      else public.support_ticket_unread_count(
        v_ticket.id, 'guest', null, v_ticket.installation_id)
    end,
    'notificationStatus', v_latest.status,
    'notificationChannel', v_latest.channel,
    'notificationAttemptCount', v_latest.attempt_count,
    'notificationErrorCode', v_latest.error_code,
    'notificationUpdatedAt', to_char(v_latest.updated_at at time zone 'utc',
                                     'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'pendingCount', (
      select count(*)::integer
      from public.support_ticket_notification_outbox o
      where o.ticket_id = v_ticket.id
        and o.status in ('pending', 'processing', 'retry')),
    'failedCount', (
      select count(*)::integer
      from public.support_ticket_notification_outbox o
      where o.ticket_id = v_ticket.id and o.status = 'failed')
  );
end;
$$;

revoke all on function public.get_ops_ticket_notification_detail(uuid)
  from public, anon;
grant execute on function public.get_ops_ticket_notification_detail(uuid)
  to authenticated;
grant execute on function public.get_ops_ticket_notification_detail(uuid)
  to service_role;

-- Ops 側の既読化（一覧・詳細を開いたとき）。
create or replace function public.mark_ops_ticket_read(p_ticket_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ticket public.support_tickets%rowtype;
  v_latest uuid;
begin
  perform public.ticket_require('ticket.read');
  v_ticket := public.ticket_assert_scope(p_ticket_id);

  select m.id into v_latest
  from public.support_ticket_messages m
  where m.ticket_id = v_ticket.id
  order by m.created_at desc limit 1;

  perform public.support_ticket_apply_read_state(
    v_ticket.id, 'admin', auth.uid(), null, v_latest);

  update public.support_tickets
  set unread_by_admin = false
  where id = v_ticket.id and unread_by_admin;

  -- 既読化は監査ログへ入れない（閲覧は日常操作）。
  return jsonb_build_object('adminUnreadCount', 0);
end;
$$;

revoke all on function public.mark_ops_ticket_read(uuid) from public, anon;
grant execute on function public.mark_ops_ticket_read(uuid) to authenticated;
grant execute on function public.mark_ops_ticket_read(uuid) to service_role;

-- 通知の全体状況（System / 一覧ヘッダ用）。
create or replace function public.get_ops_notification_outbox_summary()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case when public.has_admin_permission('ticket.read') then
    jsonb_build_object(
      'pending', count(*) filter (where status in ('pending', 'retry'))::integer,
      'processing', count(*) filter (where status = 'processing')::integer,
      'sent', count(*) filter (where status = 'sent')::integer,
      'failed', count(*) filter (where status = 'failed')::integer,
      'skipped', count(*) filter (where status = 'skipped')::integer,
      'generatedAt', to_char(now() at time zone 'utc',
                             'YYYY-MM-DD"T"HH24:MI:SS"Z"')
    )
  else null end
  from public.support_ticket_notification_outbox;
$$;

revoke all on function public.get_ops_notification_outbox_summary()
  from public, anon;
grant execute on function public.get_ops_notification_outbox_summary()
  to authenticated;
grant execute on function public.get_ops_notification_outbox_summary()
  to service_role;
