# CLOSETTA RLS ポリシー

全ユーザー系テーブルで RLS を有効化し、本人以外のデータを
読めない・更新できない・削除できないようにする。定義は
`supabase/migrations/0002_rls_policies.sql` / Storage は `0003_storage_buckets.sql`。

## 標準テーブル（user_id を持つ）

対象：user_locations / wardrobe_items / outfits / wear_logs /
purchase_memos / purchase_check_results / ai_suggestions / share_cards /
subscriptions / user_credit_balances / credit_transactions / feature_usage_logs

```sql
alter table public.<t> enable row level security;
create policy "<t>_select" on public.<t> for select using (auth.uid() = user_id);
create policy "<t>_insert" on public.<t> for insert with check (auth.uid() = user_id);
create policy "<t>_update" on public.<t> for update using (auth.uid() = user_id);
create policy "<t>_delete" on public.<t> for delete using (auth.uid() = user_id);
```

## users

`id = auth.uid()` で select / insert / update（delete は cascade 任せ）。

## 中間テーブル（親の所有者で判定）

- `outfit_items` … `outfits.user_id = auth.uid()`
- `wear_log_items` … `wear_logs.user_id = auth.uid()`

```sql
create policy "outfit_items_select" on public.outfit_items for select
  using (exists (select 1 from public.outfits o
                 where o.id = outfit_items.outfit_id and o.user_id = auth.uid()));
```

## weather_forecasts

- select：`user_locations.user_id = auth.uid()` 経由で自分の地域の予報のみ
- insert/update：ポリシーを作らず **service_role**（Edge Function）からのみ書き込み

## analytics_events / ad_events

- insert：`auth.uid() = user_id or user_id is null`（匿名計測を許可）
- select：`auth.uid() = user_id`（本人分のみ）

## Storage ポリシー

バケット：`wardrobe-images`（非公開）/ `share-cards`（非公開）/ `avatars`（公開読み取り）。
パス先頭フォルダ `{user_id}` を `auth.uid()::text` と一致させ、本人のみ操作。

```sql
create policy "wardrobe_images_insert" on storage.objects for insert
  with check (bucket_id = 'wardrobe-images'
              and (storage.foldername(name))[1] = auth.uid()::text);
```

保存パス：
```text
wardrobe-images/{user_id}/{item_id}.jpg
share-cards/{user_id}/{card_id}.png
avatars/{user_id}.jpg
```

顔写真診断用途では使用しない。
