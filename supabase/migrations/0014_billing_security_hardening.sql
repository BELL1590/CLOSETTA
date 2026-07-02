-- =============================================================
-- CLOSETTA Phase 5.28 : 課金前セキュリティ強化
--
-- 1. 課金系テーブルの本人書き込み権限を剥奪（select own のみ）
-- 2. users.plan / users.is_premium の本人 JWT からの変更を拒否
-- 3. リワードクレジット付与を atomic な RPC 化（Edge Function 専用）
--
-- 書き込みは service_role（Edge Functions）のみ。冪等に書く。
-- =============================================================

-- ------------------------------------------------------------
-- 1. 課金系テーブル：owner の insert/update/delete を剥奪
--    （0002 の一括ループが作った "{table}_insert/update/delete" を削除。
--      select own は "{table}_select" として維持・再作成）
-- ------------------------------------------------------------
do $$
declare t text;
begin
  foreach t in array array[
    'user_credit_balances',
    'credit_transactions',
    'subscriptions',
    'feature_usage_logs'
  ]
  loop
    execute format('alter table public.%I enable row level security;', t);
    -- 0002 で作られた実ポリシー名
    execute format('drop policy if exists "%s_insert" on public.%I;', t, t);
    execute format('drop policy if exists "%s_update" on public.%I;', t, t);
    execute format('drop policy if exists "%s_delete" on public.%I;', t, t);
    -- 念のため別命名のポリシーも削除（存在しなければ no-op）
    execute format('drop policy if exists "Users can insert own %s" on public.%I;', t, t);
    execute format('drop policy if exists "Users can update own %s" on public.%I;', t, t);
    execute format('drop policy if exists "Users can delete own %s" on public.%I;', t, t);
    -- select own は維持（冪等に再作成）
    execute format('drop policy if exists "%s_select" on public.%I;', t, t);
    execute format(
      'create policy "%s_select" on public.%I for select to authenticated using (auth.uid() = user_id);',
      t, t);
  end loop;
end $$;

-- ------------------------------------------------------------
-- 2. users.plan / users.is_premium は本人 JWT から変更不可
--    （service_role は auth.role() が 'service_role' のため素通り）
-- ------------------------------------------------------------
create or replace function public.prevent_user_billing_fields_update()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.role() = 'authenticated' then
    if new.plan is distinct from old.plan then
      raise exception 'plan cannot be updated by client';
    end if;
    if new.is_premium is distinct from old.is_premium then
      raise exception 'is_premium cannot be updated by client';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_prevent_user_billing_fields_update on public.users;
create trigger trg_prevent_user_billing_fields_update
  before update on public.users
  for each row
  execute function public.prevent_user_billing_fields_update();

-- ------------------------------------------------------------
-- 3. リワード付与の atomic RPC（Edge Function grant-reward-credit 専用）
--    - 冪等キーで二重付与防止
--    - 1日3回まで（UTC日基準）
--    - 付与量はサーバー固定（+1・期限24時間）
-- ------------------------------------------------------------
alter table public.credit_transactions
  add column if not exists idempotency_key text;

create unique index if not exists uq_credit_tx_user_idempotency
  on public.credit_transactions (user_id, idempotency_key)
  where idempotency_key is not null;

create or replace function public.grant_reward_credit(
  p_user_id uuid,
  p_idempotency_key text,
  p_source text default 'reward_ad'
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_today_count integer;
  v_balance record;
begin
  if p_user_id is null or p_idempotency_key is null or p_idempotency_key = '' then
    raise exception 'INVALID_INPUT';
  end if;

  -- 冪等：同一キーは再処理せず現残高を返す
  if exists (
    select 1 from public.credit_transactions
    where user_id = p_user_id and idempotency_key = p_idempotency_key
  ) then
    select * into v_balance
      from public.user_credit_balances where user_id = p_user_id;
    return jsonb_build_object(
      'granted', false, 'duplicate', true,
      'reward_credits', coalesce(v_balance.reward_credits, 0));
  end if;

  -- 1日3回まで（UTC日基準）
  select count(*) into v_today_count
    from public.credit_transactions
    where user_id = p_user_id
      and transaction_type = 'grant'
      and source = p_source
      and created_at >= date_trunc('day', now());
  if v_today_count >= 3 then
    raise exception 'REWARD_DAILY_LIMIT';
  end if;

  -- 残高を atomic に +1（行が無ければ作成）
  insert into public.user_credit_balances (user_id, reward_credits)
    values (p_user_id, 1)
    on conflict (user_id) do update
      set reward_credits = public.user_credit_balances.reward_credits + 1,
          updated_at = now();

  insert into public.credit_transactions
      (user_id, transaction_type, source, amount, expires_at, idempotency_key)
    values
      (p_user_id, 'grant', p_source, 1, now() + interval '24 hours',
       p_idempotency_key);

  -- 利用ログもサーバー側で記録（クライアントは書けない）
  insert into public.feature_usage_logs (user_id, feature_name, credit_source)
    values (p_user_id, 'reward_unlock', p_source);

  select * into v_balance
    from public.user_credit_balances where user_id = p_user_id;
  return jsonb_build_object(
    'granted', true, 'duplicate', false,
    'reward_credits', v_balance.reward_credits);
end;
$$;

-- RPC はクライアント（anon/authenticated）から直接呼べない。
-- Edge Function（service_role）のみ実行可。
revoke all on function public.grant_reward_credit(uuid, text, text) from public;
revoke all on function public.grant_reward_credit(uuid, text, text) from anon;
revoke all on function public.grant_reward_credit(uuid, text, text) from authenticated;
grant execute on function public.grant_reward_credit(uuid, text, text) to service_role;
