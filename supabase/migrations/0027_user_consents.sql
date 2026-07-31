-- =============================================================
-- CLOSETTA Phase PROD-5 : 同意管理（利用規約・プライバシーポリシー）
--
-- 新規登録時などに同意した文書のバージョンと日時を保存する。
-- - document: 'terms' | 'privacy'
-- - version: 同意時点の文書バージョン（LegalConfig.termsVersion 等）
-- - agreed_at: 同意日時
-- RLS: 本人のみ read/write（auth.uid() = user_id）。
-- unique(user_id, document) で upsert（最新の同意で更新）。冪等。
-- =============================================================

create table if not exists public.user_consents (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  document text not null check (document in ('terms', 'privacy')),
  version text not null,
  agreed_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint user_consents_user_document_key unique (user_id, document)
);

create index if not exists user_consents_user_idx
  on public.user_consents(user_id);

alter table public.user_consents enable row level security;
drop policy if exists "user_consents_select" on public.user_consents;
drop policy if exists "user_consents_insert" on public.user_consents;
drop policy if exists "user_consents_update" on public.user_consents;
create policy "user_consents_select" on public.user_consents
  for select using (auth.uid() = user_id);
create policy "user_consents_insert" on public.user_consents
  for insert with check (auth.uid() = user_id);
create policy "user_consents_update" on public.user_consents
  for update using (auth.uid() = user_id);
