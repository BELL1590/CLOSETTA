-- =============================================================
-- CLOSETTA Phase 2 : 0001 初期スキーマ（テーブル定義のみ）
-- index / trigger / function は 0004 で定義する。
-- =============================================================

create extension if not exists "pgcrypto";

-- 5.1 users
create table if not exists public.users (
  id uuid primary key references auth.users(id) on delete cascade,
  email text,
  display_name text,
  avatar_url text,
  gender text,
  style_preferences jsonb not null default '[]'::jsonb,
  usage_purposes jsonb not null default '[]'::jsonb,
  frequent_scenes jsonb not null default '[]'::jsonb,
  plan text not null default 'free',
  onboarding_completed boolean not null default false,
  default_location_id uuid,
  weather_enabled boolean not null default true,
  use_current_location boolean not null default false,
  weather_notification_enabled boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- 5.2 user_locations
create table if not exists public.user_locations (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  country text not null default 'Japan',
  prefecture text,
  city text,
  area_label text,
  latitude double precision,
  longitude double precision,
  timezone text not null default 'Asia/Tokyo',
  location_source text not null default 'manual',
  is_default boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- users.default_location_id の FK は循環参照回避のため後付け。
-- 既に部分的な public.users が存在する場合（create table if not exists がスキップ）
-- でも壊れないよう、FK の前に列の存在を保証する。
alter table public.users
  add column if not exists default_location_id uuid;
alter table public.users
  drop constraint if exists users_default_location_fk;
alter table public.users
  add constraint users_default_location_fk
  foreign key (default_location_id)
  references public.user_locations(id) on delete set null;

-- 5.3 wardrobe_items
create table if not exists public.wardrobe_items (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  image_url text,
  item_name text not null,
  main_category text not null,
  sub_category text,
  color text,
  pattern text,
  material text,
  season jsonb not null default '[]'::jsonb,
  scene jsonb not null default '[]'::jsonb,
  brand text,
  purchase_price integer,
  purchase_date date,
  purchase_store_memo text,
  current_value integer,
  condition_status text,
  ownership_status text not null default 'owned',
  sold_price integer,
  sold_date date,
  memo text,
  weather_tags jsonb not null default '[]'::jsonb,
  is_waterproof boolean not null default false,
  is_warm boolean not null default false,
  is_breathable boolean not null default false,
  uv_protection boolean not null default false,
  formal_level integer not null default 0,
  travel_friendly boolean not null default false,
  commute_friendly boolean not null default false,
  is_archived boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- 5.4 outfits
create table if not exists public.outfits (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  name text not null,
  scene text,
  season text,
  ai_generated boolean not null default false,
  favorite boolean not null default false,
  weather_context_id uuid,
  ai_comment text,
  score integer,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- 5.5 outfit_items
create table if not exists public.outfit_items (
  id uuid primary key default gen_random_uuid(),
  outfit_id uuid not null references public.outfits(id) on delete cascade,
  wardrobe_item_id uuid not null references public.wardrobe_items(id) on delete cascade,
  role text,
  created_at timestamptz not null default now()
);

-- 5.6 wear_logs
create table if not exists public.wear_logs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  outfit_id uuid references public.outfits(id) on delete set null,
  worn_date date not null,
  weather_json jsonb,
  memo text,
  created_at timestamptz not null default now()
);

-- 5.7 wear_log_items
create table if not exists public.wear_log_items (
  id uuid primary key default gen_random_uuid(),
  wear_log_id uuid not null references public.wear_logs(id) on delete cascade,
  wardrobe_item_id uuid not null references public.wardrobe_items(id) on delete cascade,
  created_at timestamptz not null default now()
);

-- 5.8 weather_forecasts
create table if not exists public.weather_forecasts (
  id uuid primary key default gen_random_uuid(),
  location_id uuid not null references public.user_locations(id) on delete cascade,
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
  fetched_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);

-- 5.9 purchase_memos
create table if not exists public.purchase_memos (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  image_url text,
  item_name text not null,
  category text,
  color text,
  brand text,
  expected_price integer,
  purchase_place_memo text,
  want_reason text,
  intended_scene text,
  hesitation_reason text,
  status text not null default 'considering',
  memo text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- 5.10 purchase_check_results
create table if not exists public.purchase_check_results (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  purchase_memo_id uuid references public.purchase_memos(id) on delete cascade,
  result_type text,
  similarity_score integer,
  compatibility_score integer,
  recommendation_level text,
  similar_item_ids jsonb not null default '[]'::jsonb,
  substitute_outfit_ids jsonb not null default '[]'::jsonb,
  ai_comment text,
  created_at timestamptz not null default now()
);

-- 5.11 ai_suggestions
create table if not exists public.ai_suggestions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  suggestion_type text not null,
  input_json jsonb,
  output_json jsonb,
  model_provider text,
  model_name text,
  estimated_cost numeric,
  created_at timestamptz not null default now()
);

-- 5.12 share_cards
create table if not exists public.share_cards (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  card_type text,
  source_type text,
  source_id uuid,
  image_url text,
  generated_text text,
  hashtags jsonb not null default '[]'::jsonb,
  template_id text,
  created_at timestamptz not null default now()
);

-- 5.13 subscriptions
create table if not exists public.subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  platform text,
  revenuecat_customer_id text,
  product_id text,
  status text not null default 'inactive',
  current_period_end timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- 5.14 user_credit_balances
create table if not exists public.user_credit_balances (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references public.users(id) on delete cascade,
  subscription_credits integer not null default 0,
  purchased_credits integer not null default 0,
  reward_credits integer not null default 0,
  campaign_credits integer not null default 0,
  updated_at timestamptz not null default now()
);

-- 5.15 credit_transactions
create table if not exists public.credit_transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  transaction_type text not null,
  source text,
  amount integer not null,
  remaining_amount integer,
  expires_at timestamptz,
  related_purchase_id text,
  related_feature_usage_id uuid,
  created_at timestamptz not null default now()
);

-- 5.16 feature_usage_logs
create table if not exists public.feature_usage_logs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  feature_name text not null,
  credit_cost integer not null default 0,
  credit_source text,
  api_provider text,
  api_model text,
  estimated_api_cost numeric,
  success boolean not null default true,
  error_message text,
  latency_ms integer,
  created_at timestamptz not null default now()
);

-- 5.17 analytics_events
create table if not exists public.analytics_events (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.users(id) on delete set null,
  anonymous_id text,
  event_name text not null,
  event_properties_json jsonb not null default '{}'::jsonb,
  media_source text,
  campaign_name text,
  platform text,
  device text,
  app_version text,
  created_at timestamptz not null default now()
);

-- 5.18 ad_events
create table if not exists public.ad_events (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.users(id) on delete set null,
  ad_unit_id text,
  ad_format text,
  placement text,
  event_type text,
  revenue numeric,
  currency text,
  network text,
  created_at timestamptz not null default now()
);
