-- =============================================================
-- CLOSETTA Phase 5.34B : Trend Dictionary MVP
--
-- 服トレンドをアプリ更新なしで差し替えるための辞書テーブル。
-- AI画像タグ付け・AIコーデ提案の Edge Function（service_role）から
-- active なトレンド候補を参照する。
--  - クライアント（authenticated/anon）からは読み書きさせない
--    （RLS 有効・ポリシーなし。参照は Edge Function 経由のみ）
--  - wardrobe_items に trend_tags text[]（default '{}'）を追加
-- 冪等に書く。
-- =============================================================

-- ------------------------------------------------------------
-- 1. trend_keywords テーブル
-- ------------------------------------------------------------
create table if not exists public.trend_keywords (
  id uuid primary key default gen_random_uuid(),
  keyword text not null,
  normalized_keyword text not null,
  label_ja text not null,
  label_en text,
  trend_type text not null,
  season text not null default 'all',
  target_gender text not null default 'all',
  source text not null default 'manual',
  score integer not null default 50,
  status text not null default 'candidate',
  valid_from date not null default current_date,
  valid_until date,
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  constraint trend_keywords_score_range check (score >= 0 and score <= 100),
  constraint trend_keywords_status_check
    check (status in ('active', 'candidate', 'expired', 'rejected')),
  constraint trend_keywords_type_check
    check (trend_type in ('style', 'item', 'color', 'material', 'silhouette',
                          'scene', 'pattern', 'brand_context', 'other')),
  constraint trend_keywords_season_check
    check (season in ('spring', 'summer', 'autumn', 'winter', 'all')),
  constraint trend_keywords_target_gender_check
    check (target_gender in ('all', 'women', 'men', 'unisex')),
  constraint trend_keywords_unique_normalized
    unique (normalized_keyword, trend_type, season, target_gender)
);

-- ------------------------------------------------------------
-- 2. index
-- ------------------------------------------------------------
create index if not exists idx_trend_keywords_status_score
  on public.trend_keywords (status, score desc);

create index if not exists idx_trend_keywords_active_validity
  on public.trend_keywords (status, valid_from, valid_until);

create index if not exists idx_trend_keywords_type
  on public.trend_keywords (trend_type);

-- ------------------------------------------------------------
-- 3. updated_at トリガ（0004 の set_updated_at を再利用）
-- ------------------------------------------------------------
drop trigger if exists trg_trend_keywords_updated_at on public.trend_keywords;
create trigger trg_trend_keywords_updated_at
  before update on public.trend_keywords
  for each row execute function public.set_updated_at();

-- ------------------------------------------------------------
-- 4. RLS：クライアント直アクセス禁止（Edge Function service_role のみ）
--    ポリシーを一切作らない＝一般ユーザーは select/insert/update/delete 不可。
-- ------------------------------------------------------------
alter table public.trend_keywords enable row level security;

-- ------------------------------------------------------------
-- 5. wardrobe_items.trend_tags（推奨A・既存アイテムは default '{}' で影響なし）
-- ------------------------------------------------------------
alter table public.wardrobe_items
  add column if not exists trend_tags text[] not null default '{}';

-- ------------------------------------------------------------
-- 6. 初期 seed（冪等 upsert・MVPは機能接続確認を優先した安全な候補）
-- ------------------------------------------------------------
insert into public.trend_keywords
  (keyword, normalized_keyword, label_ja, label_en, trend_type, season,
   target_gender, source, score, status, notes)
values
  ('シアー素材', 'sheer_material', 'シアー素材', 'Sheer material',
   'material', 'spring', 'all', 'manual', 75, 'active', 'MVP seed'),
  ('リネン', 'linen', 'リネン', 'Linen',
   'material', 'summer', 'all', 'manual', 70, 'active', 'MVP seed'),
  ('スポーツミックス', 'sports_mix', 'スポーツミックス', 'Sports mix',
   'style', 'all', 'all', 'manual', 70, 'active', 'MVP seed'),
  ('ワイドパンツ', 'wide_pants', 'ワイドパンツ', 'Wide pants',
   'silhouette', 'all', 'all', 'manual', 65, 'active', 'MVP seed'),
  ('アイスブルー', 'ice_blue', 'アイスブルー', 'Ice blue',
   'color', 'spring', 'all', 'manual', 60, 'candidate', 'MVP seed'),
  ('ユーティリティ', 'utility_style', 'ユーティリティ', 'Utility style',
   'style', 'all', 'all', 'manual', 60, 'candidate', 'MVP seed')
on conflict (normalized_keyword, trend_type, season, target_gender) do update set
  keyword = excluded.keyword,
  label_ja = excluded.label_ja,
  label_en = excluded.label_en,
  source = excluded.source,
  score = excluded.score,
  status = excluded.status,
  notes = excluded.notes,
  updated_at = now();
