-- =============================================================
-- CLOSETTA Phase 5.24 : users.design_theme（見た目テーマ）
--
-- 見た目テーマ（standard / compact / soft）をユーザーごとに保存する。
-- 未設定は default 'standard'。冪等（add column if not exists / 制約は再作成）。
-- =============================================================

alter table public.users
  add column if not exists design_theme text not null default 'standard';

-- 制約は冪等に再作成（既存があれば張り直す）
alter table public.users
  drop constraint if exists users_design_theme_check;
alter table public.users
  add constraint users_design_theme_check
  check (design_theme in ('standard', 'compact', 'soft'));
