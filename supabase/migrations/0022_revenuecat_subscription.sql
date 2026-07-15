-- =============================================================
-- CLOSETTA Phase PROD-2 : RevenueCat 購読状態・Webhook 冪等性
--
-- - 既存 public.subscriptions を拡張（App User ID = Supabase user.id 前提）
-- - plan_source を users に追加（管理者付与を RevenueCat inactive で誤って
--   Free に戻さないため）
-- - revenuecat_webhook_events（event_id unique・冪等性・最小監査）
-- - RLS：本人は自分の契約状態を read 可、write 不可。更新は service_role のみ
-- 冪等。
-- =============================================================

-- 1. subscriptions を拡張（正規化した購読状態の保存先）
alter table public.subscriptions
  add column if not exists store text,                    -- app_store / play_store
  add column if not exists environment text,              -- SANDBOX / PRODUCTION
  add column if not exists entitlement_id text,
  add column if not exists will_renew boolean not null default false,
  add column if not exists period_type text,
  add column if not exists revenuecat_app_user_id text,
  add column if not exists revenuecat_original_app_user_id text,
  add column if not exists premium_expires_at timestamptz,
  add column if not exists last_billing_event_at timestamptz,
  add column if not exists billing_synced_at timestamptz;

create unique index if not exists subscriptions_user_id_uidx
  on public.subscriptions(user_id);

-- 2. users.plan_source（plan の出所を区別。既定は revenuecat）
--    admin / promo は RevenueCat 同期で上書きしない運用にできる。
alter table public.users
  add column if not exists plan_source text not null default 'revenuecat';

-- 3. Webhook 冪等性テーブル（本文全文は保存しない・最小監査）
create table if not exists public.revenuecat_webhook_events (
  event_id text primary key,
  event_type text,
  app_user_id text,
  environment text,
  status text not null default 'received',   -- received / processed / failed
  error_code text,
  received_at timestamptz not null default now(),
  processed_at timestamptz
);

create index if not exists rc_webhook_events_received_idx
  on public.revenuecat_webhook_events(received_at desc);

-- 4. RLS
alter table public.subscriptions enable row level security;
alter table public.revenuecat_webhook_events enable row level security;

-- 本人は自分の契約状態を read 可。insert/update/delete は service_role のみ
-- （authenticated 向け write ポリシーは作らない）。
drop policy if exists "users can read own subscription" on public.subscriptions;
create policy "users can read own subscription"
  on public.subscriptions
  for select
  to authenticated
  using (auth.uid() = user_id);

-- webhook events は一般ユーザーから read/write 不可（service_role のみ）。
-- authenticated 向けポリシーを作らない（＝アクセス不可）。

-- 5. plan_source を尊重した plan 反映用の RPC（Edge Function から service_role で呼ぶ）。
--    admin / promo の plan は RevenueCat inactive で Free に戻さない。
create or replace function public.apply_revenuecat_subscription(
  p_user_id uuid,
  p_plan text,
  p_status text,
  p_entitlement_id text,
  p_product_id text,
  p_store text,
  p_environment text,
  p_will_renew boolean,
  p_expires_at timestamptz,
  p_app_user_id text,
  p_original_app_user_id text,
  p_event_at timestamptz
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_source text;
begin
  select plan_source into v_source from public.users where id = p_user_id;

  -- 契約状態は常に保存（監査・管理用）
  insert into public.subscriptions as s (
    user_id, platform, store, environment, entitlement_id, product_id,
    status, will_renew, current_period_end, premium_expires_at,
    revenuecat_app_user_id, revenuecat_original_app_user_id,
    last_billing_event_at, billing_synced_at, updated_at
  ) values (
    p_user_id, p_store, p_store, p_environment, p_entitlement_id, p_product_id,
    p_status, coalesce(p_will_renew, false), p_expires_at, p_expires_at,
    p_app_user_id, p_original_app_user_id,
    p_event_at, now(), now()
  )
  on conflict (user_id) do update set
    platform = excluded.platform,
    store = excluded.store,
    environment = excluded.environment,
    entitlement_id = excluded.entitlement_id,
    product_id = excluded.product_id,
    status = excluded.status,
    will_renew = excluded.will_renew,
    current_period_end = excluded.current_period_end,
    premium_expires_at = excluded.premium_expires_at,
    revenuecat_app_user_id = excluded.revenuecat_app_user_id,
    revenuecat_original_app_user_id = excluded.revenuecat_original_app_user_id,
    last_billing_event_at = excluded.last_billing_event_at,
    billing_synced_at = now(),
    updated_at = now();

  -- plan は plan_source が revenuecat の場合のみ RevenueCat 判定で更新。
  -- admin / promo 付与は上書きしない（誤って Free へ戻さない）。
  if v_source is null or v_source = 'revenuecat' then
    update public.users
      set plan = p_plan,
          is_premium = (p_plan = 'premium'),
          updated_at = now()
      where id = p_user_id;
  end if;
end;
$$;

revoke all on function public.apply_revenuecat_subscription(
  uuid, text, text, text, text, text, text, boolean, timestamptz, text, text,
  timestamptz
) from public, anon, authenticated;
