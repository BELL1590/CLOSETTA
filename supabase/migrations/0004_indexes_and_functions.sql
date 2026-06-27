-- =============================================================
-- CLOSETTA Phase 2 : 0004 index / trigger / function
-- =============================================================

-- ------------------------------------------------------------
-- 8.1 updated_at 自動更新関数
-- ------------------------------------------------------------
create or replace function public.set_updated_at()
returns trigger as $$
begin
  new.updated_at = now();
  return new;
end;
$$ language plpgsql;

-- 8.2 updated_at トリガ対象
do $$
declare t text;
begin
  foreach t in array array[
    'users','user_locations','wardrobe_items','outfits',
    'purchase_memos','subscriptions'
  ]
  loop
    execute format('drop trigger if exists trg_%s_updated_at on public.%I;', t, t);
    execute format(
      'create trigger trg_%s_updated_at before update on public.%I
       for each row execute function public.set_updated_at();', t, t);
  end loop;
end $$;

-- ------------------------------------------------------------
-- 新規 auth ユーザー作成時に public.users / 残高を自動生成
-- ------------------------------------------------------------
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

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ------------------------------------------------------------
-- 8.3 indexes
-- ------------------------------------------------------------
create index if not exists idx_wardrobe_items_user_id
  on public.wardrobe_items(user_id);
create index if not exists idx_wardrobe_items_user_main_category
  on public.wardrobe_items(user_id, main_category);
create index if not exists idx_wardrobe_items_user_is_archived
  on public.wardrobe_items(user_id, is_archived);
create index if not exists idx_outfits_user_id
  on public.outfits(user_id);
create index if not exists idx_wear_logs_user_worn_date
  on public.wear_logs(user_id, worn_date);
create index if not exists idx_user_locations_user_id
  on public.user_locations(user_id);
create index if not exists idx_purchase_memos_user_status
  on public.purchase_memos(user_id, status);
create index if not exists idx_ai_suggestions_user_type
  on public.ai_suggestions(user_id, suggestion_type);
create index if not exists idx_share_cards_user_card_type
  on public.share_cards(user_id, card_type);
create index if not exists idx_feature_usage_logs_user_feature
  on public.feature_usage_logs(user_id, feature_name);
create index if not exists idx_analytics_events_user_event
  on public.analytics_events(user_id, event_name);
create index if not exists idx_weather_forecasts_location_date
  on public.weather_forecasts(location_id, forecast_date);

-- 中間テーブルの結合用
create index if not exists idx_outfit_items_outfit_id
  on public.outfit_items(outfit_id);
create index if not exists idx_outfit_items_wardrobe_item_id
  on public.outfit_items(wardrobe_item_id);
create index if not exists idx_wear_log_items_wear_log_id
  on public.wear_log_items(wear_log_id);
create index if not exists idx_wear_log_items_wardrobe_item_id
  on public.wear_log_items(wardrobe_item_id);

-- ------------------------------------------------------------
-- 着用統計ビュー（アイテム単位の着用回数・最終着用日）
-- ------------------------------------------------------------
create or replace view public.item_wear_stats as
select
  wli.wardrobe_item_id,
  count(*)::int as wear_count,
  max(wl.worn_date) as last_worn_date
from public.wear_log_items wli
join public.wear_logs wl on wl.id = wli.wear_log_id
group by wli.wardrobe_item_id;

-- ------------------------------------------------------------
-- 利用回数集計関数（Free/Premium 制限チェック用）
-- ------------------------------------------------------------
create or replace function public.count_feature_usage_today(
  p_user_id uuid, p_feature_name text
) returns integer language sql stable as $$
  select count(*)::int
  from public.feature_usage_logs
  where user_id = p_user_id
    and feature_name = p_feature_name
    and success = true
    and created_at >= date_trunc('day', now() at time zone 'Asia/Tokyo')
                      at time zone 'Asia/Tokyo';
$$;

create or replace function public.count_feature_usage_this_month(
  p_user_id uuid, p_feature_name text
) returns integer language sql stable as $$
  select count(*)::int
  from public.feature_usage_logs
  where user_id = p_user_id
    and feature_name = p_feature_name
    and success = true
    and created_at >= date_trunc('month', now() at time zone 'Asia/Tokyo')
                      at time zone 'Asia/Tokyo';
$$;
