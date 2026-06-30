-- =============================================================
-- CLOSETTA Phase 5.21 : 購入予定メモの画像・商品URL・優先度・買う前チェック
--
-- 画像の正は Supabase Storage（private bucket purchase-memo-images）。
-- DB には storage path を保存し、表示時に signed URL を生成する。
-- メモ数制限は件数のみ（画像容量では制限しない）。
-- このファイルは冪等（add column if not exists / drop policy if exists）。
-- =============================================================

-- 1. purchase_memos のカラム追加（冪等）
alter table public.purchase_memos
  add column if not exists image_storage_path text,
  add column if not exists thumbnail_storage_path text,
  add column if not exists image_size_bytes bigint,
  add column if not exists thumbnail_size_bytes bigint,
  add column if not exists original_image_size_bytes bigint,
  add column if not exists image_width integer,
  add column if not exists image_height integer,
  add column if not exists image_mime_type text,
  add column if not exists image_compressed boolean not null default false,
  add column if not exists product_url text,
  add column if not exists priority text,
  add column if not exists pre_purchase_check jsonb not null default '{}'::jsonb;

-- 2. 専用 Storage バケット（private・本人のみ）
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'purchase-memo-images',
  'purchase-memo-images',
  false,
  5242880, -- 5MB（アプリ側では圧縮で1MB前後を目標）
  array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do update
set public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

-- 3. Storage RLS（本人の {auth.uid()}/... フォルダ配下のみ操作可）
drop policy if exists "purchase_memo_images_select" on storage.objects;
drop policy if exists "purchase_memo_images_insert" on storage.objects;
drop policy if exists "purchase_memo_images_update" on storage.objects;
drop policy if exists "purchase_memo_images_delete" on storage.objects;

create policy "purchase_memo_images_select" on storage.objects for select to authenticated
  using (bucket_id = 'purchase-memo-images' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "purchase_memo_images_insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'purchase-memo-images' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "purchase_memo_images_update" on storage.objects for update to authenticated
  using (bucket_id = 'purchase-memo-images' and (storage.foldername(name))[1] = auth.uid()::text)
  with check (bucket_id = 'purchase-memo-images' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "purchase_memo_images_delete" on storage.objects for delete to authenticated
  using (bucket_id = 'purchase-memo-images' and (storage.foldername(name))[1] = auth.uid()::text);
