-- =============================================================
-- CLOSETTA Phase 5.15 : weather_cache（実天気キャッシュ）
--
-- get-weather Edge Function が WeatherAPI.com の結果を正規化して保存する。
-- Flutter からは直接 insert せず、Edge Function（service role）が書き込む。
-- 本人のみ select 可能（RLS）。冪等。
-- =============================================================

create extension if not exists "pgcrypto";

create table if not exists public.weather_cache (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  prefecture text,
  city text,
  region_name text,
  weather_area text,
  query text not null,
  provider text not null default 'weatherapi',
  current_temp_c numeric,
  feelslike_c numeric,
  condition_text text,
  condition_icon text,
  condition_code int,
  humidity int,
  precip_mm numeric,
  wind_kph numeric,
  uv numeric,
  is_day int,
  forecast_date date,
  max_temp_c numeric,
  min_temp_c numeric,
  daily_chance_of_rain int,
  raw jsonb,
  fetched_at timestamptz not null default now(),
  expires_at timestamptz not null,
  created_at timestamptz not null default now()
);

create index if not exists weather_cache_user_city_idx
  on public.weather_cache(user_id, prefecture, city, fetched_at desc);

create index if not exists weather_cache_expires_idx
  on public.weather_cache(expires_at);

alter table public.weather_cache enable row level security;

-- 本人のみ select。insert/update は Edge Function（service role）が行う。
drop policy if exists "users can read own weather cache" on public.weather_cache;
create policy "users can read own weather cache"
  on public.weather_cache
  for select
  to authenticated
  using (auth.uid() = user_id);
