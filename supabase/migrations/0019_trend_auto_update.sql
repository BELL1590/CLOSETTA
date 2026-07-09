-- =============================================================
-- CLOSETTA Phase 5.35 : Trend Auto Update MVP
--
-- trend_keywords を AI による月次候補生成で更新するための土台。
--  - 実行履歴 trend_update_runs（RLS 有効・ポリシーなし＝クライアント不可視）
--  - trend_keywords に自動更新用メタ情報を追加
--  - 自動生成は必ず status='candidate'。既存 active は壊さない
--    （active 化は管理者が SQL で行う。Edge Function 側でルール担保）
-- 冪等に書く。
-- =============================================================

-- ------------------------------------------------------------
-- 1. 実行履歴テーブル trend_update_runs
-- ------------------------------------------------------------
create table if not exists public.trend_update_runs (
  id uuid primary key default gen_random_uuid(),
  source text not null default 'gemini_google_search',
  locale text not null default 'ja-JP',
  target_region text not null default 'Japan',
  period_yyyymm text not null,
  mode text not null default 'candidate_only',
  status text not null default 'running',
  model_research text,
  model_normalize text,
  candidate_count integer not null default 0,
  inserted_count integer not null default 0,
  updated_count integer not null default 0,
  skipped_count integer not null default 0,
  error_message text,
  summary jsonb not null default '{}'::jsonb,
  started_at timestamptz not null default now(),
  finished_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint trend_update_runs_status_check
    check (status in ('running', 'success', 'failed', 'dry_run')),
  constraint trend_update_runs_mode_check
    check (mode in ('candidate_only', 'dry_run')),
  constraint trend_update_runs_period_check
    check (period_yyyymm ~ '^\d{4}-\d{2}$')
);

drop trigger if exists trg_trend_update_runs_updated_at
  on public.trend_update_runs;
create trigger trg_trend_update_runs_updated_at
  before update on public.trend_update_runs
  for each row execute function public.set_updated_at();

-- クライアント直アクセス禁止（Edge Function service_role のみ）
alter table public.trend_update_runs enable row level security;

-- ------------------------------------------------------------
-- 2. trend_keywords に自動更新用メタ情報を追加
--    （0018 と重複しないカラムのみ。source は 0018 に既存のため据え置き）
-- ------------------------------------------------------------
alter table public.trend_keywords
  add column if not exists source_kind text not null default 'manual',
  add column if not exists source_query text,
  add column if not exists source_urls text[] not null default '{}',
  add column if not exists evidence_summary text,
  add column if not exists evidence_count integer not null default 0,
  add column if not exists last_seen_at timestamptz,
  add column if not exists auto_batch_id uuid
    references public.trend_update_runs(id) on delete set null;

-- index（status_score は 0018 で作成済み・if not exists で冪等）
create index if not exists idx_trend_keywords_status_score
  on public.trend_keywords (status, score desc);

create index if not exists idx_trend_keywords_auto_batch_id
  on public.trend_keywords (auto_batch_id);

create index if not exists idx_trend_keywords_last_seen_at
  on public.trend_keywords (last_seen_at desc);
