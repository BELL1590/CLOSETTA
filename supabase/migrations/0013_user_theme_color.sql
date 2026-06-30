-- =============================================================
-- CLOSETTA Phase 5.24.1 : users.theme_color（テーマカラー）
--
-- レイアウトは standard 固定。ユーザーには色だけ選ばせる。
-- design_theme は将来用に温存（UIからは非表示）。
-- 冪等（add column if not exists / 制約は再作成）。
-- =============================================================

alter table public.users
  add column if not exists theme_color text not null default 'closetta_pink';

alter table public.users
  drop constraint if exists users_theme_color_check;
alter table public.users
  add constraint users_theme_color_check
  check (theme_color in (
    'closetta_pink',
    'latte_beige',
    'mocha_brown',
    'mint',
    'lavender'
  ));

-- 開発中補正：design_theme は standard に揃える（UIで選ばせないため）。
update public.users
set design_theme = 'standard', updated_at = now()
where design_theme is distinct from 'standard';
