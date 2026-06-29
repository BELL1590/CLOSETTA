-- =============================================================
-- CLOSETTA Phase 5.16 : 市区町村 lat/lon 対応
--
-- users に天気取得用の緯度経度・位置ソース・市区町村コードを追加。
-- weather_cache にも lat/lon を保存して、座標ベースのキャッシュ照合を可能にする。
-- 冪等。
-- =============================================================

alter table public.users
  add column if not exists weather_lat double precision,
  add column if not exists weather_lon double precision,
  add column if not exists weather_location_source text,
  add column if not exists municipality_code text;

alter table public.weather_cache
  add column if not exists weather_lat double precision,
  add column if not exists weather_lon double precision;

create index if not exists idx_weather_cache_user_city_latlon
  on public.weather_cache (
    user_id,
    prefecture,
    city,
    weather_lat,
    weather_lon,
    fetched_at desc
  );
