-- =============================================================
-- CLOSETTA Phase 5.9 : wardrobe_items 画像カラム + Storage 強化
--
-- 画像の正は Supabase Storage（private bucket wardrobe-images）。
-- DB には storage path を保存し、表示時に signed URL を生成する。
-- このファイルは冪等（add column if not exists / on conflict do update）。
-- =============================================================

-- 8. wardrobe_items の画像関連カラム（冪等）
alter table public.wardrobe_items
  add column if not exists image_storage_path text,
  add column if not exists thumbnail_storage_path text,
  add column if not exists image_url text,
  add column if not exists image_local_path text,
  add column if not exists image_size_bytes bigint,
  add column if not exists original_image_size_bytes bigint,
  add column if not exists image_width integer,
  add column if not exists image_height integer,
  add column if not exists image_mime_type text,
  add column if not exists image_compressed boolean not null default false;

-- 6. wardrobe-images bucket を private + サイズ/MIME制限で整える（既存があれば更新）
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'wardrobe-images',
  'wardrobe-images',
  false,
  5242880, -- 5MB（アプリ側では圧縮で1MB前後を目標）
  array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do update
set public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

-- 7. Storage RLS（本人の {auth.uid()}/... フォルダ配下のみ操作可）。
-- 0003 で同等ポリシーを作成済みだが、単体適用でも成立するよう再定義（冪等）。
drop policy if exists "wardrobe_images_select" on storage.objects;
drop policy if exists "wardrobe_images_insert" on storage.objects;
drop policy if exists "wardrobe_images_update" on storage.objects;
drop policy if exists "wardrobe_images_delete" on storage.objects;

create policy "wardrobe_images_select" on storage.objects for select to authenticated
  using (bucket_id = 'wardrobe-images' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "wardrobe_images_insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'wardrobe-images' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "wardrobe_images_update" on storage.objects for update to authenticated
  using (bucket_id = 'wardrobe-images' and (storage.foldername(name))[1] = auth.uid()::text)
  with check (bucket_id = 'wardrobe-images' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "wardrobe_images_delete" on storage.objects for delete to authenticated
  using (bucket_id = 'wardrobe-images' and (storage.foldername(name))[1] = auth.uid()::text);
