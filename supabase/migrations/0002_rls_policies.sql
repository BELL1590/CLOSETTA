-- =============================================================
-- CLOSETTA Phase 2 : 0002 RLS ポリシー
-- 全ユーザー系テーブルで RLS を有効化し、本人のみアクセス可能にする。
-- 中間テーブルは親テーブルの所有者で判定する。
-- =============================================================

-- ------------------------------------------------------------
-- users（id = auth.uid()）
-- ------------------------------------------------------------
alter table public.users enable row level security;
drop policy if exists "users_select" on public.users;
drop policy if exists "users_insert" on public.users;
drop policy if exists "users_update" on public.users;
create policy "users_select" on public.users for select using (auth.uid() = id);
create policy "users_insert" on public.users for insert with check (auth.uid() = id);
create policy "users_update" on public.users for update using (auth.uid() = id);

-- ------------------------------------------------------------
-- user_id を持つ標準テーブル：本人のみ全操作
-- ------------------------------------------------------------
do $$
declare t text;
begin
  foreach t in array array[
    'user_locations','wardrobe_items','outfits','wear_logs',
    'purchase_memos','purchase_check_results','ai_suggestions',
    'share_cards','subscriptions','user_credit_balances',
    'credit_transactions','feature_usage_logs'
  ]
  loop
    execute format('alter table public.%I enable row level security;', t);
    execute format('drop policy if exists "%s_select" on public.%I;', t, t);
    execute format('drop policy if exists "%s_insert" on public.%I;', t, t);
    execute format('drop policy if exists "%s_update" on public.%I;', t, t);
    execute format('drop policy if exists "%s_delete" on public.%I;', t, t);
    execute format('create policy "%s_select" on public.%I for select using (auth.uid() = user_id);', t, t);
    execute format('create policy "%s_insert" on public.%I for insert with check (auth.uid() = user_id);', t, t);
    execute format('create policy "%s_update" on public.%I for update using (auth.uid() = user_id);', t, t);
    execute format('create policy "%s_delete" on public.%I for delete using (auth.uid() = user_id);', t, t);
  end loop;
end $$;

-- ------------------------------------------------------------
-- outfit_items（親 outfits の所有者で判定）
-- ------------------------------------------------------------
alter table public.outfit_items enable row level security;
drop policy if exists "outfit_items_select" on public.outfit_items;
drop policy if exists "outfit_items_insert" on public.outfit_items;
drop policy if exists "outfit_items_delete" on public.outfit_items;
create policy "outfit_items_select" on public.outfit_items for select
  using (exists (select 1 from public.outfits o where o.id = outfit_items.outfit_id and o.user_id = auth.uid()));
create policy "outfit_items_insert" on public.outfit_items for insert
  with check (exists (select 1 from public.outfits o where o.id = outfit_items.outfit_id and o.user_id = auth.uid()));
create policy "outfit_items_delete" on public.outfit_items for delete
  using (exists (select 1 from public.outfits o where o.id = outfit_items.outfit_id and o.user_id = auth.uid()));

-- ------------------------------------------------------------
-- wear_log_items（親 wear_logs の所有者で判定）
-- ------------------------------------------------------------
alter table public.wear_log_items enable row level security;
drop policy if exists "wear_log_items_select" on public.wear_log_items;
drop policy if exists "wear_log_items_insert" on public.wear_log_items;
drop policy if exists "wear_log_items_delete" on public.wear_log_items;
create policy "wear_log_items_select" on public.wear_log_items for select
  using (exists (select 1 from public.wear_logs w where w.id = wear_log_items.wear_log_id and w.user_id = auth.uid()));
create policy "wear_log_items_insert" on public.wear_log_items for insert
  with check (exists (select 1 from public.wear_logs w where w.id = wear_log_items.wear_log_id and w.user_id = auth.uid()));
create policy "wear_log_items_delete" on public.wear_log_items for delete
  using (exists (select 1 from public.wear_logs w where w.id = wear_log_items.wear_log_id and w.user_id = auth.uid()));

-- ------------------------------------------------------------
-- weather_forecasts（自分の location に紐づくものを参照可。
-- 書き込みは service_role（RLSをバイパス）想定）
-- ------------------------------------------------------------
alter table public.weather_forecasts enable row level security;
drop policy if exists "weather_forecasts_select" on public.weather_forecasts;
create policy "weather_forecasts_select" on public.weather_forecasts for select
  using (exists (select 1 from public.user_locations l where l.id = weather_forecasts.location_id and l.user_id = auth.uid()));

-- ------------------------------------------------------------
-- analytics_events / ad_events（匿名計測を許可：user_id is null 可）
-- ------------------------------------------------------------
alter table public.analytics_events enable row level security;
drop policy if exists "analytics_events_insert" on public.analytics_events;
drop policy if exists "analytics_events_select" on public.analytics_events;
create policy "analytics_events_insert" on public.analytics_events for insert
  with check (auth.uid() = user_id or user_id is null);
create policy "analytics_events_select" on public.analytics_events for select
  using (auth.uid() = user_id);

alter table public.ad_events enable row level security;
drop policy if exists "ad_events_insert" on public.ad_events;
drop policy if exists "ad_events_select" on public.ad_events;
create policy "ad_events_insert" on public.ad_events for insert
  with check (auth.uid() = user_id or user_id is null);
create policy "ad_events_select" on public.ad_events for select
  using (auth.uid() = user_id);
