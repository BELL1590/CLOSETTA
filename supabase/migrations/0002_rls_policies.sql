-- =============================================================
-- CLOSETTA v1 RLS ポリシー
-- 仕様書 8. RLS方針 に対応
-- 全ユーザー系テーブルで RLS を有効化し、本人のみアクセス可能とする
-- =============================================================

-- -------------------------------------------------------------
-- users（本人の行のみ）
-- -------------------------------------------------------------
alter table public.users enable row level security;

create policy "Users can select own profile"
  on public.users for select using (auth.uid() = id);
create policy "Users can insert own profile"
  on public.users for insert with check (auth.uid() = id);
create policy "Users can update own profile"
  on public.users for update using (auth.uid() = id);

-- -------------------------------------------------------------
-- user_locations
-- -------------------------------------------------------------
alter table public.user_locations enable row level security;

create policy "Users can select own locations"
  on public.user_locations for select using (auth.uid() = user_id);
create policy "Users can insert own locations"
  on public.user_locations for insert with check (auth.uid() = user_id);
create policy "Users can update own locations"
  on public.user_locations for update using (auth.uid() = user_id);
create policy "Users can delete own locations"
  on public.user_locations for delete using (auth.uid() = user_id);

-- -------------------------------------------------------------
-- wardrobe_items
-- -------------------------------------------------------------
alter table public.wardrobe_items enable row level security;

create policy "Users can select own wardrobe items"
  on public.wardrobe_items for select using (auth.uid() = user_id);
create policy "Users can insert own wardrobe items"
  on public.wardrobe_items for insert with check (auth.uid() = user_id);
create policy "Users can update own wardrobe items"
  on public.wardrobe_items for update using (auth.uid() = user_id);
create policy "Users can delete own wardrobe items"
  on public.wardrobe_items for delete using (auth.uid() = user_id);

-- -------------------------------------------------------------
-- outfits
-- -------------------------------------------------------------
alter table public.outfits enable row level security;

create policy "Users can select own outfits"
  on public.outfits for select using (auth.uid() = user_id);
create policy "Users can insert own outfits"
  on public.outfits for insert with check (auth.uid() = user_id);
create policy "Users can update own outfits"
  on public.outfits for update using (auth.uid() = user_id);
create policy "Users can delete own outfits"
  on public.outfits for delete using (auth.uid() = user_id);

-- -------------------------------------------------------------
-- outfit_items（親 outfit の所有者で判定）
-- -------------------------------------------------------------
alter table public.outfit_items enable row level security;

create policy "Users can select own outfit items"
  on public.outfit_items for select
  using (exists (
    select 1 from public.outfits o
    where o.id = outfit_items.outfit_id and o.user_id = auth.uid()
  ));
create policy "Users can insert own outfit items"
  on public.outfit_items for insert
  with check (exists (
    select 1 from public.outfits o
    where o.id = outfit_items.outfit_id and o.user_id = auth.uid()
  ));
create policy "Users can delete own outfit items"
  on public.outfit_items for delete
  using (exists (
    select 1 from public.outfits o
    where o.id = outfit_items.outfit_id and o.user_id = auth.uid()
  ));

-- -------------------------------------------------------------
-- wear_logs
-- -------------------------------------------------------------
alter table public.wear_logs enable row level security;

create policy "Users can select own wear logs"
  on public.wear_logs for select using (auth.uid() = user_id);
create policy "Users can insert own wear logs"
  on public.wear_logs for insert with check (auth.uid() = user_id);
create policy "Users can update own wear logs"
  on public.wear_logs for update using (auth.uid() = user_id);
create policy "Users can delete own wear logs"
  on public.wear_logs for delete using (auth.uid() = user_id);

-- -------------------------------------------------------------
-- wear_log_items（親 wear_log の所有者で判定）
-- -------------------------------------------------------------
alter table public.wear_log_items enable row level security;

create policy "Users can select own wear log items"
  on public.wear_log_items for select
  using (exists (
    select 1 from public.wear_logs w
    where w.id = wear_log_items.wear_log_id and w.user_id = auth.uid()
  ));
create policy "Users can insert own wear log items"
  on public.wear_log_items for insert
  with check (exists (
    select 1 from public.wear_logs w
    where w.id = wear_log_items.wear_log_id and w.user_id = auth.uid()
  ));
create policy "Users can delete own wear log items"
  on public.wear_log_items for delete
  using (exists (
    select 1 from public.wear_logs w
    where w.id = wear_log_items.wear_log_id and w.user_id = auth.uid()
  ));

-- -------------------------------------------------------------
-- weather_forecasts（自分の location に紐づくものを参照可。書き込みは service_role を想定）
-- -------------------------------------------------------------
alter table public.weather_forecasts enable row level security;

create policy "Users can select own location forecasts"
  on public.weather_forecasts for select
  using (exists (
    select 1 from public.user_locations l
    where l.id = weather_forecasts.location_id and l.user_id = auth.uid()
  ));

-- -------------------------------------------------------------
-- purchase_memos
-- -------------------------------------------------------------
alter table public.purchase_memos enable row level security;

create policy "Users can select own purchase memos"
  on public.purchase_memos for select using (auth.uid() = user_id);
create policy "Users can insert own purchase memos"
  on public.purchase_memos for insert with check (auth.uid() = user_id);
create policy "Users can update own purchase memos"
  on public.purchase_memos for update using (auth.uid() = user_id);
create policy "Users can delete own purchase memos"
  on public.purchase_memos for delete using (auth.uid() = user_id);

-- -------------------------------------------------------------
-- purchase_check_results
-- -------------------------------------------------------------
alter table public.purchase_check_results enable row level security;

create policy "Users can select own purchase check results"
  on public.purchase_check_results for select using (auth.uid() = user_id);
create policy "Users can insert own purchase check results"
  on public.purchase_check_results for insert with check (auth.uid() = user_id);
create policy "Users can delete own purchase check results"
  on public.purchase_check_results for delete using (auth.uid() = user_id);

-- -------------------------------------------------------------
-- ai_suggestions
-- -------------------------------------------------------------
alter table public.ai_suggestions enable row level security;

create policy "Users can select own ai suggestions"
  on public.ai_suggestions for select using (auth.uid() = user_id);
create policy "Users can insert own ai suggestions"
  on public.ai_suggestions for insert with check (auth.uid() = user_id);

-- -------------------------------------------------------------
-- share_cards
-- -------------------------------------------------------------
alter table public.share_cards enable row level security;

create policy "Users can select own share cards"
  on public.share_cards for select using (auth.uid() = user_id);
create policy "Users can insert own share cards"
  on public.share_cards for insert with check (auth.uid() = user_id);
create policy "Users can delete own share cards"
  on public.share_cards for delete using (auth.uid() = user_id);

-- -------------------------------------------------------------
-- subscriptions
-- -------------------------------------------------------------
alter table public.subscriptions enable row level security;

create policy "Users can select own subscriptions"
  on public.subscriptions for select using (auth.uid() = user_id);
create policy "Users can insert own subscriptions"
  on public.subscriptions for insert with check (auth.uid() = user_id);
create policy "Users can update own subscriptions"
  on public.subscriptions for update using (auth.uid() = user_id);

-- -------------------------------------------------------------
-- user_credit_balances
-- -------------------------------------------------------------
alter table public.user_credit_balances enable row level security;

create policy "Users can select own credit balance"
  on public.user_credit_balances for select using (auth.uid() = user_id);
create policy "Users can insert own credit balance"
  on public.user_credit_balances for insert with check (auth.uid() = user_id);
create policy "Users can update own credit balance"
  on public.user_credit_balances for update using (auth.uid() = user_id);

-- -------------------------------------------------------------
-- credit_transactions
-- -------------------------------------------------------------
alter table public.credit_transactions enable row level security;

create policy "Users can select own credit transactions"
  on public.credit_transactions for select using (auth.uid() = user_id);
create policy "Users can insert own credit transactions"
  on public.credit_transactions for insert with check (auth.uid() = user_id);

-- -------------------------------------------------------------
-- feature_usage_logs
-- -------------------------------------------------------------
alter table public.feature_usage_logs enable row level security;

create policy "Users can select own feature usage logs"
  on public.feature_usage_logs for select using (auth.uid() = user_id);
create policy "Users can insert own feature usage logs"
  on public.feature_usage_logs for insert with check (auth.uid() = user_id);

-- -------------------------------------------------------------
-- analytics_events（本人分の参照・追加のみ。匿名は anonymous_id 利用）
-- -------------------------------------------------------------
alter table public.analytics_events enable row level security;

create policy "Users can insert own analytics events"
  on public.analytics_events for insert
  with check (auth.uid() = user_id or user_id is null);
create policy "Users can select own analytics events"
  on public.analytics_events for select using (auth.uid() = user_id);

-- -------------------------------------------------------------
-- ad_events
-- -------------------------------------------------------------
alter table public.ad_events enable row level security;

create policy "Users can insert own ad events"
  on public.ad_events for insert
  with check (auth.uid() = user_id or user_id is null);
create policy "Users can select own ad events"
  on public.ad_events for select using (auth.uid() = user_id);

-- =============================================================
-- 新規 auth ユーザー作成時に public.users / 残高 を自動生成
-- =============================================================
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.users (id, email)
  values (new.id, new.email)
  on conflict (id) do nothing;

  insert into public.user_credit_balances (user_id)
  values (new.id)
  on conflict (user_id) do nothing;

  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();
