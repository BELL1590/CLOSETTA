-- =============================================================
-- CLOSETTA Phase UI-1 : デザインスキン「CLOSETTA Rose」
--
-- users.design_theme に 'closettaRose' を追加。
-- 既存値（standard/compact/soft/atelier/notebook）は互換のため許可を維持。冪等。
-- =============================================================

alter table public.users
  drop constraint if exists users_design_theme_check;
alter table public.users
  add constraint users_design_theme_check
  check (design_theme in (
    'standard', 'compact', 'soft', 'atelier', 'notebook', 'closettaRose'
  ));
