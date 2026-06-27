-- =============================================================
-- CLOSETTA Phase 2 : 0003 Storage バケットとポリシー
-- パス先頭フォルダを {user_id} とし、本人のみ読み書き可能。
--   wardrobe-images/{user_id}/{item_id}.jpg
--   share-cards/{user_id}/{card_id}.png
--   avatars/{user_id}.jpg
-- 顔写真診断用途では使用しない。
-- =============================================================

insert into storage.buckets (id, name, public)
values
  ('wardrobe-images', 'wardrobe-images', false),
  ('share-cards', 'share-cards', false),
  ('avatars', 'avatars', true)
on conflict (id) do nothing;

-- ------------------------------------------------------------
-- wardrobe-images（非公開・本人のみ）
-- ------------------------------------------------------------
drop policy if exists "wardrobe_images_select" on storage.objects;
drop policy if exists "wardrobe_images_insert" on storage.objects;
drop policy if exists "wardrobe_images_update" on storage.objects;
drop policy if exists "wardrobe_images_delete" on storage.objects;
create policy "wardrobe_images_select" on storage.objects for select
  using (bucket_id = 'wardrobe-images' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "wardrobe_images_insert" on storage.objects for insert
  with check (bucket_id = 'wardrobe-images' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "wardrobe_images_update" on storage.objects for update
  using (bucket_id = 'wardrobe-images' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "wardrobe_images_delete" on storage.objects for delete
  using (bucket_id = 'wardrobe-images' and (storage.foldername(name))[1] = auth.uid()::text);

-- ------------------------------------------------------------
-- share-cards（非公開・本人のみ）
-- ------------------------------------------------------------
drop policy if exists "share_cards_select" on storage.objects;
drop policy if exists "share_cards_insert" on storage.objects;
drop policy if exists "share_cards_delete" on storage.objects;
create policy "share_cards_select" on storage.objects for select
  using (bucket_id = 'share-cards' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "share_cards_insert" on storage.objects for insert
  with check (bucket_id = 'share-cards' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "share_cards_delete" on storage.objects for delete
  using (bucket_id = 'share-cards' and (storage.foldername(name))[1] = auth.uid()::text);

-- ------------------------------------------------------------
-- avatars（公開読み取り・本人のみ書き込み）
-- ------------------------------------------------------------
drop policy if exists "avatars_select" on storage.objects;
drop policy if exists "avatars_insert" on storage.objects;
drop policy if exists "avatars_update" on storage.objects;
drop policy if exists "avatars_delete" on storage.objects;
create policy "avatars_select" on storage.objects for select
  using (bucket_id = 'avatars');
create policy "avatars_insert" on storage.objects for insert
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "avatars_update" on storage.objects for update
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "avatars_delete" on storage.objects for delete
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
