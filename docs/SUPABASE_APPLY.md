# Supabase へのスキーマ適用（重要）

⚠️ **migration ファイルを作成しただけでは Supabase Cloud には反映されません。**
Cloud 側で `public.users` が存在しない状態（`relation "public.users" does not exist`）は、
migration が未適用であることが原因です。下記のいずれかで適用してください。

## 方法A：Supabase CLI（推奨）

```bash
supabase link --project-ref <your-project-ref>
supabase db push   # supabase/migrations/0001 → 0006 を順に適用
```

## 方法B：SQL Editor で手動実行

CLI が使えない場合は、Supabase Dashboard → SQL Editor で
`supabase/migrations/` の各ファイルを **0001 → 0006 の順**に貼り付けて実行します。

最低限「ログイン後の Onboarding 地域保存」を通すだけなら、
**`0005_users_region_columns.sql` 単体**でも `public.users`（地域カラム・RLS・
Authトリガ・既存ユーザー補完）が整います（このファイルは自己完結・冪等）。
ただし wardrobe_items 等の他テーブルも使うため、最終的には全 migration を適用してください。

## エラー: `column "default_location_id" ... does not exist`（42703）への対処

```
ERROR: 42703: column "default_location_id" referenced in foreign key constraint does not exist
```

これは、**列の足りない部分的な `public.users` が既に存在**している状態で
`0001` を実行したときに起きます（`create table if not exists` が既存テーブルを
スキップし、その後の FK 追加で `default_location_id` 列が無く失敗）。

対処は次のいずれか：

- **`0005_users_region_columns.sql` を実行する。** アプリが使う全カラム
  （`default_location_id` 含む）を `add column if not exists` で補完するため、
  部分的な users テーブルが完全な状態に修復されます。その後 `0001` も通ります。
- 既に修正済みの `0001` は FK 追加の直前に
  `alter table public.users add column if not exists default_location_id uuid;`
  を行うため、最新の `0001` を実行すれば単体でもエラーになりません。

> どちらも冪等です。迷ったら **`0005` → `0001`（または `0001→0005`）** の順で
> 再実行すれば回復します。

## 既存 Auth ユーザーの補完（手動）

trigger 追加前から存在する Auth ユーザーを `public.users` に補完：

```sql
insert into public.users (id, email, plan, onboarding_completed, created_at, updated_at)
select id, email, 'free', false, now(), now()
from auth.users
where id not in (select id from public.users)
on conflict (id) do nothing;
```

（`0005_users_region_columns.sql` の末尾にも同等の補完 SQL を含めています）

## 適用後の確認

```sql
select id, email, plan, prefecture, city, region_name, weather_area,
       onboarding_completed, onboarding_completed_at
from public.users;
```

- ログインユーザーが自分の行だけ select/insert/update できる（RLS）
- Onboarding で地域保存 → `onboarding_completed = true` に更新される

## 画像保存（Phase 5.9 / `0006_wardrobe_image_columns.sql`）

服・小物の画像は **private bucket `wardrobe-images`** に保存し、表示時に
signed URL を生成します（DBには storage path のみ保存）。`0006` で以下を整えます。

- `wardrobe_items` に画像カラム追加（`image_storage_path` / `thumbnail_storage_path`
  / `image_size_bytes` / `original_image_size_bytes` / `image_width` / `image_height`
  / `image_mime_type` / `image_compressed` / `image_url` / `image_local_path`）
- `wardrobe-images` bucket を private + `file_size_limit` 5MB + 画像MIME制限に更新
- Storage RLS（`{auth.uid()}/...` 配下のみ select/insert/update/delete）

保存パスは `{user_id}/{item_id}/original.jpg`（一覧用に `thumb.jpg` も生成）。
アプリ側で長辺1600px・JPEG品質82へ圧縮（EXIFは再エンコードで除去）してから upload します。

**削除（Phase 5.10）**: アイテム削除・画像削除時は Storage の original/thumb も
`storage.objects` の delete policy（`wardrobe_images_delete`）経由で削除します。
DB削除を優先し、Storage削除に失敗してもユーザー操作は完了扱い（`dart:developer` に記録）。
パスは固定で upsert 上書きのため、画像変更時の孤児は基本発生しません。

確認SQL：

```sql
select id, name, image_storage_path, thumbnail_storage_path,
       image_size_bytes, original_image_size_bytes, image_compressed
from public.wardrobe_items order by created_at desc limit 20;
```

## 既存ユーザーの天気連動を有効化（開発用SQL）

天気連動は「ユーザーが明示的にOFFにしない限りON」。アプリ側は `weather_enabled`
が null なら true 扱いにし、Onboarding/地域変更時に `weather_enabled=true` を保存する。
過去データで `weather_enabled` が null/false のまま天気が出ないユーザーは、開発用に補正：

```sql
-- 開発用。本番で全員ONにするかは運用判断。
update public.users
set
  weather_enabled = true,
  use_current_location = false,
  updated_at = now()
where weather_enabled is null
   or weather_enabled = false;
```

## セキュリティ

- Flutter 側に置くのは `SUPABASE_URL` と `SUPABASE_ANON_KEY` のみ。
- `service_role` キーや AI/天気の秘密鍵は Flutter に置かない（Edge Functions の secrets）。
- 画像 upload もログインユーザーの anon セッション + Storage RLS で行い、service_role は使わない。
