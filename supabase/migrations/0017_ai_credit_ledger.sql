-- =============================================================
-- CLOSETTA Phase 5.30 : AIクレジット台帳化・AI利用基盤
--
-- credit_transactions を AIクレジット履歴の「正の台帳」として整備し、
-- AI利用時の消費（consume）／失敗時の返却（refund）をサーバー側 RPC で
-- atomic・冪等に行う。クライアントからは残高を直接増減できない状態を維持する
-- （0014 で owner 書き込みは剥奪済み。RPC は service_role のみ実行可）。
--
-- 消費順: campaign_credits → reward_credits → subscription_credits → purchased_credits
-- AI 1回 = 1クレジット（単一バケットから消費）。冪等キーで二重消費/二重返却を防ぐ。
-- 冪等に書く。
-- =============================================================

-- ------------------------------------------------------------
-- 1. credit_transactions の台帳カラム整備
--    idempotency_key は 0014 で追加済み（重複追加しない）。
-- ------------------------------------------------------------
alter table public.credit_transactions
  add column if not exists request_id text;
alter table public.credit_transactions
  add column if not exists balance_after integer;
alter table public.credit_transactions
  add column if not exists metadata jsonb not null default '{}'::jsonb;

-- 冪等 unique index は 0014 の uq_credit_tx_user_idempotency
--   (user_id, idempotency_key) where idempotency_key is not null を再利用する。
--   （同等 index があるため idx_credit_transactions_user_idempotency は作らない）

-- request_id での参照用 index
create index if not exists idx_credit_transactions_user_request
  on public.credit_transactions (user_id, request_id, created_at desc)
  where request_id is not null;

-- ------------------------------------------------------------
-- 2. 総残高ヘルパ（4バケット合計）
-- ------------------------------------------------------------
create or replace function public.ai_credit_total(p_user_id uuid)
returns integer
language sql
security definer
set search_path = public
as $$
  select coalesce(
    (select campaign_credits + reward_credits
            + subscription_credits + purchased_credits
       from public.user_credit_balances
      where user_id = p_user_id), 0);
$$;

-- ------------------------------------------------------------
-- 3. RPC: consume_ai_credit（AI利用開始時に 1 消費）
--    - service_role のみ実行可
--    - 同一 request_id は二重消費しない（idempotency_key）
--    - 残高不足は ok=false / INSUFFICIENT_CREDIT
--    - 消費順に従い、最初の残高のあるバケットから 1 減らす
-- ------------------------------------------------------------
create or replace function public.consume_ai_credit(
  p_user_id uuid,
  p_request_id text,
  p_feature text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_idem text;
  v_existing record;
  v_bal record;
  v_bucket text;
  v_total integer;
  v_after integer;
begin
  if p_user_id is null or p_request_id is null or p_request_id = '' then
    raise exception 'INVALID_INPUT';
  end if;

  v_idem := 'ai_consume:' || p_user_id || ':' || p_request_id;

  -- 冪等：同一 request_id の消費が既にあれば、その結果を返す（二重消費しない）
  select * into v_existing
    from public.credit_transactions
   where user_id = p_user_id and idempotency_key = v_idem;
  if found then
    return jsonb_build_object(
      'ok', true,
      'alreadyProcessed', true,
      'requestId', p_request_id,
      'balanceAfter', coalesce(v_existing.balance_after,
                               public.ai_credit_total(p_user_id)),
      'bucket', v_existing.metadata->>'bucket');
  end if;

  -- 残高行をロック（無ければ残高0扱い＝不足）
  select * into v_bal
    from public.user_credit_balances
   where user_id = p_user_id
   for update;
  if not found then
    return jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_CREDIT');
  end if;

  v_total := v_bal.campaign_credits + v_bal.reward_credits
             + v_bal.subscription_credits + v_bal.purchased_credits;
  if v_total < 1 then
    return jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_CREDIT');
  end if;

  -- 消費順：campaign → reward → subscription → purchased
  if v_bal.campaign_credits > 0 then
    v_bucket := 'campaign_credits';
    update public.user_credit_balances
       set campaign_credits = campaign_credits - 1, updated_at = now()
     where user_id = p_user_id;
  elsif v_bal.reward_credits > 0 then
    v_bucket := 'reward_credits';
    update public.user_credit_balances
       set reward_credits = reward_credits - 1, updated_at = now()
     where user_id = p_user_id;
  elsif v_bal.subscription_credits > 0 then
    v_bucket := 'subscription_credits';
    update public.user_credit_balances
       set subscription_credits = subscription_credits - 1, updated_at = now()
     where user_id = p_user_id;
  else
    v_bucket := 'purchased_credits';
    update public.user_credit_balances
       set purchased_credits = purchased_credits - 1, updated_at = now()
     where user_id = p_user_id;
  end if;

  v_after := v_total - 1;

  -- 台帳に ai_consume を記録（amount は負・balance_after は総残高）
  insert into public.credit_transactions
      (user_id, transaction_type, source, amount, balance_after,
       request_id, idempotency_key, metadata)
    values
      (p_user_id, 'ai_consume', p_feature, -1, v_after,
       p_request_id, v_idem,
       jsonb_build_object('feature', p_feature, 'bucket', v_bucket,
                          'request_id', p_request_id));

  -- 利用ログ（サーバー側でのみ記録）
  insert into public.feature_usage_logs
      (user_id, feature_name, credit_cost, credit_source, success)
    values (p_user_id, p_feature, 1, v_bucket, true);

  return jsonb_build_object(
    'ok', true, 'alreadyProcessed', false,
    'requestId', p_request_id, 'balanceAfter', v_after, 'bucket', v_bucket);

exception
  when unique_violation then
    -- 競合で同一 request_id が同時挿入された場合も二重消費させない
    return jsonb_build_object(
      'ok', true, 'alreadyProcessed', true,
      'requestId', p_request_id,
      'balanceAfter', public.ai_credit_total(p_user_id));
end;
$$;

-- ------------------------------------------------------------
-- 4. RPC: refund_ai_credit（AI失敗時に同一 request_id の消費を1回だけ返却）
--    - service_role のみ実行可
--    - 対応する consume がある場合のみ返却
--    - 同一 request_id の refund は二重返却しない
--    - 返却先は消費元バケット（metadata.bucket）。不明時は reward_credits
-- ------------------------------------------------------------
create or replace function public.refund_ai_credit(
  p_user_id uuid,
  p_request_id text,
  p_reason text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_consume_idem text;
  v_refund_idem text;
  v_consume record;
  v_bucket text;
  v_after integer;
begin
  if p_user_id is null or p_request_id is null or p_request_id = '' then
    raise exception 'INVALID_INPUT';
  end if;

  v_consume_idem := 'ai_consume:' || p_user_id || ':' || p_request_id;
  v_refund_idem  := 'ai_refund:'  || p_user_id || ':' || p_request_id;

  -- 二重返却防止：既に refund 済みなら現残高を返す
  if exists (
    select 1 from public.credit_transactions
     where user_id = p_user_id and idempotency_key = v_refund_idem
  ) then
    return jsonb_build_object(
      'ok', true, 'alreadyRefunded', true,
      'requestId', p_request_id,
      'balanceAfter', public.ai_credit_total(p_user_id));
  end if;

  -- 対応する consume が無ければ安全に no-op（返す残高は現状のまま）
  select * into v_consume
    from public.credit_transactions
   where user_id = p_user_id and idempotency_key = v_consume_idem;
  if not found then
    return jsonb_build_object(
      'ok', false, 'code', 'NO_CONSUME',
      'requestId', p_request_id,
      'balanceAfter', public.ai_credit_total(p_user_id));
  end if;

  -- 消費元バケットへ +1 で戻す（不明時は reward_credits）
  v_bucket := coalesce(v_consume.metadata->>'bucket', 'reward_credits');

  -- 残高行が無ければ作成してから加算
  insert into public.user_credit_balances (user_id) values (p_user_id)
    on conflict (user_id) do nothing;

  if v_bucket = 'campaign_credits' then
    update public.user_credit_balances
       set campaign_credits = campaign_credits + 1, updated_at = now()
     where user_id = p_user_id;
  elsif v_bucket = 'subscription_credits' then
    update public.user_credit_balances
       set subscription_credits = subscription_credits + 1, updated_at = now()
     where user_id = p_user_id;
  elsif v_bucket = 'purchased_credits' then
    update public.user_credit_balances
       set purchased_credits = purchased_credits + 1, updated_at = now()
     where user_id = p_user_id;
  else
    update public.user_credit_balances
       set reward_credits = reward_credits + 1, updated_at = now()
     where user_id = p_user_id;
  end if;

  v_after := public.ai_credit_total(p_user_id);

  insert into public.credit_transactions
      (user_id, transaction_type, source, amount, balance_after,
       request_id, idempotency_key, metadata)
    values
      (p_user_id, 'ai_refund', p_reason, 1, v_after,
       p_request_id, v_refund_idem,
       jsonb_build_object('reason', p_reason, 'bucket', v_bucket,
                          'request_id', p_request_id));

  return jsonb_build_object(
    'ok', true, 'alreadyRefunded', false,
    'requestId', p_request_id, 'balanceAfter', v_after);

exception
  when unique_violation then
    return jsonb_build_object(
      'ok', true, 'alreadyRefunded', true,
      'requestId', p_request_id,
      'balanceAfter', public.ai_credit_total(p_user_id));
end;
$$;

-- ------------------------------------------------------------
-- 5. RPC 権限：クライアント（anon/authenticated）から直呼び禁止
--    Edge Function（service_role）のみ実行可。
-- ------------------------------------------------------------
revoke all on function public.ai_credit_total(uuid) from public;
revoke all on function public.ai_credit_total(uuid) from anon;
revoke all on function public.ai_credit_total(uuid) from authenticated;
grant execute on function public.ai_credit_total(uuid) to service_role;

revoke all on function public.consume_ai_credit(uuid, text, text) from public;
revoke all on function public.consume_ai_credit(uuid, text, text) from anon;
revoke all on function public.consume_ai_credit(uuid, text, text) from authenticated;
grant execute on function public.consume_ai_credit(uuid, text, text) to service_role;

revoke all on function public.refund_ai_credit(uuid, text, text) from public;
revoke all on function public.refund_ai_credit(uuid, text, text) from anon;
revoke all on function public.refund_ai_credit(uuid, text, text) from authenticated;
grant execute on function public.refund_ai_credit(uuid, text, text) to service_role;
