-- =============================================================
-- CLOSETTA Phase PROD-3 : AdMob Rewarded SSV（セッション・冪等・原子的付与）
--
-- - ad_reward_sessions: 視聴前に発行する opaque セッション（短時間有効・1回限り）
-- - admob_ssv_transactions: Google SSV callback の transaction_id 冪等記録
--   （callback 全文は保存しない・最小監査のみ）
-- - consume_ad_reward_session RPC: 1トランザクションで
--   transaction記録 → session消費 → 既存 grant_reward_credit（+1・日次3回）
-- - RLS: 一般ユーザーは read/write 不可（service_role のみ）
-- 冪等。
-- =============================================================

create table if not exists public.ad_reward_sessions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  reward_type text not null default 'ai_credit',
  reward_amount integer not null default 1,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  consumed_at timestamptz
);

create index if not exists ad_reward_sessions_user_idx
  on public.ad_reward_sessions(user_id, created_at desc);

create table if not exists public.admob_ssv_transactions (
  transaction_id text primary key,
  session_id uuid references public.ad_reward_sessions(id) on delete set null,
  user_id uuid,
  ad_unit text,
  reward_amount numeric,
  key_id text,
  status text not null default 'received',
  received_at timestamptz not null default now(),
  processed_at timestamptz
);

-- RLS: 一般ユーザーは一切アクセス不可（authenticated 向けポリシーを作らない）
alter table public.ad_reward_sessions enable row level security;
alter table public.admob_ssv_transactions enable row level security;

-- 原子的付与 RPC（admob-reward-ssv Edge Function 専用・service_role）
-- 返り値: {granted, duplicate, error}
create or replace function public.consume_ad_reward_session(
  p_session_id uuid,
  p_transaction_id text,
  p_ad_unit text,
  p_reward_amount numeric,
  p_key_id text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_session record;
begin
  if p_session_id is null or p_transaction_id is null or
     p_transaction_id = '' then
    return jsonb_build_object('granted', false, 'error', 'INVALID_INPUT');
  end if;

  -- 冪等: 同一 transaction は再処理しない（Google の再送は 200 で止める）
  if exists (
    select 1 from public.admob_ssv_transactions
    where transaction_id = p_transaction_id
  ) then
    return jsonb_build_object('granted', false, 'duplicate', true);
  end if;

  -- セッションをロックして検証（存在・未使用・期限内・数量一致）
  select * into v_session
    from public.ad_reward_sessions
    where id = p_session_id
    for update;

  if v_session is null then
    insert into public.admob_ssv_transactions
        (transaction_id, session_id, ad_unit, reward_amount, key_id, status,
         processed_at)
      values (p_transaction_id, null, p_ad_unit, p_reward_amount, p_key_id,
              'session_not_found', now());
    return jsonb_build_object('granted', false, 'error', 'SESSION_NOT_FOUND');
  end if;
  if v_session.consumed_at is not null then
    insert into public.admob_ssv_transactions
        (transaction_id, session_id, user_id, ad_unit, reward_amount, key_id,
         status, processed_at)
      values (p_transaction_id, p_session_id, v_session.user_id, p_ad_unit,
              p_reward_amount, p_key_id, 'session_already_used', now());
    return jsonb_build_object(
        'granted', false, 'error', 'SESSION_ALREADY_USED');
  end if;
  if v_session.expires_at < now() then
    insert into public.admob_ssv_transactions
        (transaction_id, session_id, user_id, ad_unit, reward_amount, key_id,
         status, processed_at)
      values (p_transaction_id, p_session_id, v_session.user_id, p_ad_unit,
              p_reward_amount, p_key_id, 'session_expired', now());
    return jsonb_build_object('granted', false, 'error', 'SESSION_EXPIRED');
  end if;
  if p_reward_amount is not null and
     p_reward_amount::integer <> v_session.reward_amount then
    insert into public.admob_ssv_transactions
        (transaction_id, session_id, user_id, ad_unit, reward_amount, key_id,
         status, processed_at)
      values (p_transaction_id, p_session_id, v_session.user_id, p_ad_unit,
              p_reward_amount, p_key_id, 'amount_mismatch', now());
    return jsonb_build_object('granted', false, 'error', 'AMOUNT_MISMATCH');
  end if;

  -- transaction 記録 + session 消費 + 付与（同一トランザクションで原子的）
  insert into public.admob_ssv_transactions
      (transaction_id, session_id, user_id, ad_unit, reward_amount, key_id,
       status)
    values (p_transaction_id, p_session_id, v_session.user_id, p_ad_unit,
            p_reward_amount, p_key_id, 'processing');

  update public.ad_reward_sessions
     set consumed_at = now()
   where id = p_session_id;

  -- 既存の付与RPC（+1・24h期限・日次3回・feature_usage_logs）を再利用。
  -- 日次上限はサーバー時刻で判定（端末時刻を信用しない）。
  begin
    perform public.grant_reward_credit(
        v_session.user_id, 'ssv:' || p_transaction_id, 'reward_ad');
  exception when others then
    if sqlerrm like '%REWARD_DAILY_LIMIT%' then
      -- 上限到達は再送させない（200 側で返す）。session は消費済みのまま。
      update public.admob_ssv_transactions
         set status = 'daily_limit', processed_at = now()
       where transaction_id = p_transaction_id;
      return jsonb_build_object(
          'granted', false, 'error', 'REWARD_DAILY_LIMIT');
    end if;
    raise;
  end;

  update public.admob_ssv_transactions
     set status = 'granted', processed_at = now()
   where transaction_id = p_transaction_id;

  return jsonb_build_object('granted', true, 'duplicate', false);
end;
$$;

revoke all on function public.consume_ad_reward_session(
  uuid, text, text, numeric, text
) from public, anon, authenticated;
