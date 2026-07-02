-- =============================================================
-- CLOSETTA Phase 5.29 : デザインスキン（洋裁室 / クローゼット手帳）
--
-- users.design_theme に 'atelier'（案A 洋裁室）と 'notebook'（案C 手帳）を追加。
-- 既存値（standard/compact/soft）は互換のため許可を維持。冪等。
-- =============================================================

alter table public.users
  drop constraint if exists users_design_theme_check;
alter table public.users
  add constraint users_design_theme_check
  check (design_theme in ('standard', 'compact', 'soft', 'atelier', 'notebook'));
