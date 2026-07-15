-- =============================================================
-- CLOSETTA Phase PROD-1A : weather_cache に日中予報の condition を分離保存
--
-- 従来は現在天気の condition_text だけを保存し、cache 復元時に
-- today.conditionText へも同じ値を流用していた。外部APIでは現在天気と
-- 日中予報の condition が異なりうるため、today_condition_text を分離する。
--
-- 後方互換:
--  - 旧行（today_condition_text が null）は Edge 側で condition_text へ
--    フォールバックする（fromCacheRow: row.today_condition_text ?? row.condition_text）。
--  - 既存 raw カラムは削除しない（新規 insert では書き込まないだけ）。
-- 冪等。
-- =============================================================

alter table public.weather_cache
  add column if not exists today_condition_text text;
