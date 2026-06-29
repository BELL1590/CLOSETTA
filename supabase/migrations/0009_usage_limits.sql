-- =============================================================
-- CLOSETTA Phase 5.17
-- Storage使用量・画像枚数・Free制限
-- =============================================================

-- thumbnail 容量を分けて管理（既存データは null 可）。
alter table public.wardrobe_items
  add column if not exists thumbnail_size_bytes bigint;

-- 将来の集計・管理用スナップショット（今回は必須ではない）。
create table if not exists public.storage_usage_snapshots (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  item_count integer not null default 0,
  image_count integer not null default 0,
  storage_bytes bigint not null default 0,
  plan text not null default 'free',
  is_premium boolean not null default false,
  captured_at timestamptz not null default now()
);

alter table public.storage_usage_snapshots enable row level security;

drop policy if exists "storage_usage_snapshots_select_own" on public.storage_usage_snapshots;
create policy "storage_usage_snapshots_select_own"
  on public.storage_usage_snapshots
  for select
  to authenticated
  using (user_id = auth.uid());

-- insert/update/delete は今後の Edge Function / admin 用途。Flutter からは insert しない。

create index if not exists idx_storage_usage_snapshots_user_captured
  on public.storage_usage_snapshots(user_id, captured_at desc);

create index if not exists idx_wardrobe_items_user_created
  on public.wardrobe_items(user_id, created_at desc);

create index if not exists idx_wardrobe_items_user_image_storage
  on public.wardrobe_items(user_id, image_storage_path)
  where image_storage_path is not null;
