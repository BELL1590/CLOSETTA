---
name: supabase-migration-rls
description: CLOSETTAのSupabaseスキーマ変更・RLSポリシー・Storageバケットを安全に追加するスキル。テーブル追加/カラム変更/ポリシー追加/Storage設定を行うときに使用する。
---

# Supabase Migration & RLS Skill

`supabase/migrations/` への変更を、既存の規約に沿って安全に追加するためのスキル。

## 既存ファイル構成

- `0001_initial_schema.sql` … テーブル・トリガ・集計関数
- `0002_rls_policies.sql` … RLS有効化・ポリシー・新規ユーザー初期化トリガ
- `0003_storage_buckets.sql` … Storageバケットとポリシー
- `0004`〜`0013` … 機能追加分（画像カラム / weather_cache / usage / 購入予定メモ画像・
  サブカテゴリ / design_theme / theme_color）。**最新の連番は `ls supabase/migrations/` で確認**。

新規変更は**既存ファイルを編集せず、連番の新ファイル**を追加する。
本番適用済みのマイグレーションは書き換えない。

## 冪等性の規約（このリポジトリの実運用・0005以降で必須）

Dashboard の SQL Editor から単体適用しても安全なように、**全文を冪等に**書く。

- 列追加: `add column if not exists`
- テーブル: `create table if not exists`
- ポリシー: `drop policy if exists "..." → create policy "..."`（張り直し）
- 制約: `drop constraint if exists → add constraint`
- バケット: `insert into storage.buckets ... on conflict (id) do update`

## テーブル追加の定型

```sql
create table public.<table> (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.users(id) on delete cascade not null,
  -- 列定義 ...
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);
create index idx_<table>_user_id on public.<table>(user_id);
create trigger trg_<table>_updated_at
  before update on public.<table>
  for each row execute function public.set_updated_at();
```

## RLS の必須ルール

**全ユーザー系テーブルで RLS を有効化**し、本人のみ select/insert/update/delete。

```sql
alter table public.<table> enable row level security;

create policy "select own <table>" on public.<table>
  for select using (auth.uid() = user_id);
create policy "insert own <table>" on public.<table>
  for insert with check (auth.uid() = user_id);
create policy "update own <table>" on public.<table>
  for update using (auth.uid() = user_id);
create policy "delete own <table>" on public.<table>
  for delete using (auth.uid() = user_id);
```

- 子テーブル（例 outfit_items）は**親の所有者**を `exists(...)` で判定する
- service_role のみ書き込むテーブルは insert/update ポリシーを作らない

## Storage

- パスは先頭フォルダを `{user_id}` にし、本人のみ読み書き
  例: `wardrobe-images/{user_id}/{item_id}.jpg`
- 公開が必要なバケット（avatars）のみ select を全体公開にする

## 適用前チェック

1. RLS を有効化したか（`alter table ... enable row level security;`）
2. 4種のポリシー（または用途に応じた組合せ）を作ったか
3. FK の `on delete` 挙動は適切か（cascade / set null）
4. インデックスを `user_id` や検索キーに付けたか
5. `updated_at` トリガを付けたか

## 動作確認

```bash
supabase db reset      # ローカルで全マイグレーション再適用
supabase db push       # リモートへ反映
```
