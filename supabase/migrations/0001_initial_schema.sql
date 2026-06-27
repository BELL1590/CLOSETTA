-- =============================================================
-- CLOSETTA v1 初期スキーマ
-- 仕様書 7. DB設計 に対応
-- =============================================================

-- 拡張
create extension if not exists "pgcrypto";

-- updated_at 自動更新トリガ関数
create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

-- =============================================================
-- 7.1 users
-- =============================================================
create table public.users (
  id uuid primary key references auth.users(id) on delete cascade,
  email text,
  display_name text,
  avatar_url text,
  gender text,
  style_preferences jsonb default '[]'::jsonb,
  usage_purposes jsonb default '[]'::jsonb,
  frequent_scenes jsonb default '[]'::jsonb,
  plan text default 'free',
  onboarding_completed boolean default false,
  default_location_id uuid,
  weather_enabled boolean default true,
  use_current_location boolean default false,
  weather_notification_enabled boolean default false,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

create trigger trg_users_updated_at
  before update on public.users
  for each row execute function public.set_updated_at();

-- =============================================================
-- 7.2 user_locations
-- =============================================================
create table public.user_locations (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.users(id) on delete cascade not null,
  country text default 'Japan',
  prefecture text,
  city text,
  area_label text,
  latitude double precision,
  longitude double precision,
  timezone text default 'Asia/Tokyo',
  location_source text default 'manual',
  is_default boolean default false,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

create index idx_user_locations_user_id on public.user_locations(user_id);

create trigger trg_user_locations_updated_at
  before update on public.user_locations
  for each row execute function public.set_updated_at();

-- users.default_location_id の FK は後付け（循環参照回避）
alter table public.users
  add constraint users_default_location_fk
  foreign key (default_location_id) references public.user_locations(id) on delete set null;

-- =============================================================
-- 7.3 wardrobe_items
-- =============================================================
create table public.wardrobe_items (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.users(id) on delete cascade not null,
  image_url text,
  item_name text,
  main_category text not null,
  sub_category text,
  color text,
  pattern text,
  material text,
  season jsonb default '[]'::jsonb,
  scene jsonb default '[]'::jsonb,
  brand text,
  purchase_price integer,
  purchase_date date,
  purchase_store_memo text,
  current_value integer,
  condition_status text,
  ownership_status text default 'owned',
  sold_price integer,
  sold_date date,
  memo text,
  weather_tags jsonb default '[]'::jsonb,
  is_waterproof boolean default false,
  is_warm boolean default false,
  is_breathable boolean default false,
  uv_protection boolean default false,
  formal_level integer default 0,
  travel_friendly boolean default false,
  commute_friendly boolean default false,
  is_archived boolean default false,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

create index idx_wardrobe_items_user_id on public.wardrobe_items(user_id);
create index idx_wardrobe_items_main_category on public.wardrobe_items(main_category);

create trigger trg_wardrobe_items_updated_at
  before update on public.wardrobe_items
  for each row execute function public.set_updated_at();

-- =============================================================
-- 7.4 outfits
-- =============================================================
create table public.outfits (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.users(id) on delete cascade not null,
  name text,
  scene text,
  season text,
  ai_generated boolean default false,
  favorite boolean default false,
  weather_context_id uuid,
  ai_comment text,
  score integer,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

create index idx_outfits_user_id on public.outfits(user_id);

create trigger trg_outfits_updated_at
  before update on public.outfits
  for each row execute function public.set_updated_at();

-- =============================================================
-- 7.5 outfit_items
-- =============================================================
create table public.outfit_items (
  id uuid primary key default gen_random_uuid(),
  outfit_id uuid references public.outfits(id) on delete cascade not null,
  wardrobe_item_id uuid references public.wardrobe_items(id) on delete cascade not null,
  role text
);

create index idx_outfit_items_outfit_id on public.outfit_items(outfit_id);
create index idx_outfit_items_wardrobe_item_id on public.outfit_items(wardrobe_item_id);

-- =============================================================
-- 7.6 wear_logs
-- =============================================================
create table public.wear_logs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.users(id) on delete cascade not null,
  outfit_id uuid references public.outfits(id) on delete set null,
  worn_date date not null,
  weather_json jsonb,
  memo text,
  created_at timestamptz default now()
);

create index idx_wear_logs_user_id on public.wear_logs(user_id);
create index idx_wear_logs_worn_date on public.wear_logs(worn_date);

-- =============================================================
-- 7.7 wear_log_items
-- =============================================================
create table public.wear_log_items (
  id uuid primary key default gen_random_uuid(),
  wear_log_id uuid references public.wear_logs(id) on delete cascade not null,
  wardrobe_item_id uuid references public.wardrobe_items(id) on delete cascade not null
);

create index idx_wear_log_items_wear_log_id on public.wear_log_items(wear_log_id);
create index idx_wear_log_items_wardrobe_item_id on public.wear_log_items(wardrobe_item_id);

-- =============================================================
-- 7.8 weather_forecasts
-- =============================================================
create table public.weather_forecasts (
  id uuid primary key default gen_random_uuid(),
  location_id uuid references public.user_locations(id) on delete cascade not null,
  forecast_date date not null,
  forecast_hour integer,
  weather_code text,
  weather_label text,
  temperature numeric,
  apparent_temperature numeric,
  temp_max numeric,
  temp_min numeric,
  precipitation_probability numeric,
  precipitation_amount numeric,
  humidity numeric,
  wind_speed numeric,
  uv_index numeric,
  source text,
  fetched_at timestamptz default now()
);

create index idx_weather_forecasts_location_date on public.weather_forecasts(location_id, forecast_date);

-- =============================================================
-- 7.9 purchase_memos
-- =============================================================
create table public.purchase_memos (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.users(id) on delete cascade not null,
  image_url text,
  item_name text,
  category text,
  color text,
  brand text,
  expected_price integer,
  purchase_place_memo text,
  want_reason text,
  intended_scene text,
  hesitation_reason text,
  status text default 'considering',
  memo text,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

create index idx_purchase_memos_user_id on public.purchase_memos(user_id);

create trigger trg_purchase_memos_updated_at
  before update on public.purchase_memos
  for each row execute function public.set_updated_at();

-- =============================================================
-- 7.10 purchase_check_results
-- =============================================================
create table public.purchase_check_results (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.users(id) on delete cascade not null,
  purchase_memo_id uuid references public.purchase_memos(id) on delete cascade,
  result_type text,
  similarity_score integer,
  compatibility_score integer,
  recommendation_level text,
  similar_item_ids jsonb default '[]'::jsonb,
  substitute_outfit_ids jsonb default '[]'::jsonb,
  ai_comment text,
  created_at timestamptz default now()
);

create index idx_purchase_check_results_user_id on public.purchase_check_results(user_id);

-- =============================================================
-- 7.11 ai_suggestions
-- =============================================================
create table public.ai_suggestions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.users(id) on delete cascade not null,
  suggestion_type text not null,
  input_json jsonb,
  output_json jsonb,
  model_provider text,
  model_name text,
  estimated_cost numeric,
  created_at timestamptz default now()
);

create index idx_ai_suggestions_user_id on public.ai_suggestions(user_id);

-- =============================================================
-- 7.12 share_cards
-- =============================================================
create table public.share_cards (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.users(id) on delete cascade not null,
  card_type text,
  source_type text,
  source_id uuid,
  image_url text,
  generated_text text,
  hashtags jsonb default '[]'::jsonb,
  template_id text,
  created_at timestamptz default now()
);

create index idx_share_cards_user_id on public.share_cards(user_id);

-- =============================================================
-- 7.13 subscriptions
-- =============================================================
create table public.subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.users(id) on delete cascade not null,
  platform text,
  revenuecat_customer_id text,
  product_id text,
  status text default 'inactive',
  current_period_end timestamptz,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

create index idx_subscriptions_user_id on public.subscriptions(user_id);

create trigger trg_subscriptions_updated_at
  before update on public.subscriptions
  for each row execute function public.set_updated_at();

-- =============================================================
-- 7.14 user_credit_balances
-- =============================================================
create table public.user_credit_balances (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.users(id) on delete cascade not null unique,
  subscription_credits integer default 0,
  purchased_credits integer default 0,
  reward_credits integer default 0,
  campaign_credits integer default 0,
  updated_at timestamptz default now()
);

create trigger trg_user_credit_balances_updated_at
  before update on public.user_credit_balances
  for each row execute function public.set_updated_at();

-- =============================================================
-- 7.15 credit_transactions
-- =============================================================
create table public.credit_transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.users(id) on delete cascade not null,
  transaction_type text,
  source text,
  amount integer not null,
  remaining_amount integer,
  expires_at timestamptz,
  related_purchase_id text,
  related_feature_usage_id uuid,
  created_at timestamptz default now()
);

create index idx_credit_transactions_user_id on public.credit_transactions(user_id);

-- =============================================================
-- 7.16 feature_usage_logs
-- =============================================================
create table public.feature_usage_logs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.users(id) on delete cascade not null,
  feature_name text not null,
  credit_cost integer default 0,
  credit_source text,
  api_provider text,
  api_model text,
  estimated_api_cost numeric,
  success boolean default true,
  error_message text,
  latency_ms integer,
  created_at timestamptz default now()
);

create index idx_feature_usage_logs_user_id on public.feature_usage_logs(user_id);
create index idx_feature_usage_logs_feature_created on public.feature_usage_logs(user_id, feature_name, created_at);

-- =============================================================
-- 7.17 analytics_events
-- =============================================================
create table public.analytics_events (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.users(id) on delete set null,
  anonymous_id text,
  event_name text not null,
  event_properties_json jsonb default '{}'::jsonb,
  media_source text,
  campaign_name text,
  platform text,
  device text,
  app_version text,
  created_at timestamptz default now()
);

create index idx_analytics_events_user_id on public.analytics_events(user_id);
create index idx_analytics_events_event_name on public.analytics_events(event_name);

-- =============================================================
-- 7.18 ad_events
-- =============================================================
create table public.ad_events (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.users(id) on delete set null,
  ad_unit_id text,
  ad_format text,
  placement text,
  event_type text,
  revenue numeric,
  currency text,
  network text,
  created_at timestamptz default now()
);

create index idx_ad_events_user_id on public.ad_events(user_id);
