-- =============================================================
-- CLOSETTA v1 ストレージバケット + ヘルパー
-- 仕様書 9. Supabase Storage に対応
-- =============================================================

-- -------------------------------------------------------------
-- バケット作成
-- wardrobe-images / share-cards : 非公開（署名URL想定）
-- avatars : 公開
-- -------------------------------------------------------------
insert into storage.buckets (id, name, public)
values
  ('wardrobe-images', 'wardrobe-images', false),
  ('share-cards', 'share-cards', false),
  ('avatars', 'avatars', true)
on conflict (id) do nothing;

-- -------------------------------------------------------------
-- ストレージRLS
-- パス先頭フォルダを {user_id} とし、本人のみ読み書き可能
-- 例: wardrobe-images/{user_id}/{item_id}.jpg
-- -------------------------------------------------------------

-- wardrobe-images
create policy "wardrobe-images owner read"
  on storage.objects for select
  using (bucket_id = 'wardrobe-images' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "wardrobe-images owner insert"
  on storage.objects for insert
  with check (bucket_id = 'wardrobe-images' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "wardrobe-images owner update"
  on storage.objects for update
  using (bucket_id = 'wardrobe-images' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "wardrobe-images owner delete"
  on storage.objects for delete
  using (bucket_id = 'wardrobe-images' and (storage.foldername(name))[1] = auth.uid()::text);

-- share-cards
create policy "share-cards owner read"
  on storage.objects for select
  using (bucket_id = 'share-cards' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "share-cards owner insert"
  on storage.objects for insert
  with check (bucket_id = 'share-cards' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "share-cards owner delete"
  on storage.objects for delete
  using (bucket_id = 'share-cards' and (storage.foldername(name))[1] = auth.uid()::text);

-- avatars（公開バケット：読みは全体公開、書きは本人のみ）
create policy "avatars public read"
  on storage.objects for select
  using (bucket_id = 'avatars');
create policy "avatars owner insert"
  on storage.objects for insert
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "avatars owner update"
  on storage.objects for update
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "avatars owner delete"
  on storage.objects for delete
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);

-- =============================================================
-- ヘルパー：着用回数 / 最終着用日（アイテム単位）
-- wear_log_items から集計するビュー
-- =============================================================
create or replace view public.item_wear_stats as
select
  wli.wardrobe_item_id,
  count(*)::int as wear_count,
  max(wl.worn_date) as last_worn_date
from public.wear_log_items wli
join public.wear_logs wl on wl.id = wli.wear_log_id
group by wli.wardrobe_item_id;

-- =============================================================
-- ヘルパー：当日のAIコーデ提案利用回数（Free制限チェック用）
-- =============================================================
create or replace function public.count_feature_usage_today(
  p_user_id uuid,
  p_feature_name text
)
returns integer
language sql
stable
as $$
  select count(*)::int
  from public.feature_usage_logs
  where user_id = p_user_id
    and feature_name = p_feature_name
    and success = true
    and created_at >= date_trunc('day', now() at time zone 'Asia/Tokyo')
                      at time zone 'Asia/Tokyo';
$$;

-- =============================================================
-- ヘルパー：当月の機能利用回数（月次制限チェック用）
-- =============================================================
create or replace function public.count_feature_usage_this_month(
  p_user_id uuid,
  p_feature_name text
)
returns integer
language sql
stable
as $$
  select count(*)::int
  from public.feature_usage_logs
  where user_id = p_user_id
    and feature_name = p_feature_name
    and success = true
    and created_at >= date_trunc('month', now() at time zone 'Asia/Tokyo')
                      at time zone 'Asia/Tokyo';
$$;
