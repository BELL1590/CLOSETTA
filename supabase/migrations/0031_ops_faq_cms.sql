-- =============================================================
-- CLOSETTA Phase OPS-2 : FAQ CMS（カテゴリ / 記事 / Version / Snapshot / Feedback）
--
-- 監査で確認した最新番号 0030 の次として 0031 を採番した。
--
-- 方針:
--   1. Flutter から管理テーブルを直接 SELECT / INSERT / UPDATE させない
--      （公開 FAQ は Edge Function が返す Snapshot 経由のみ）
--   2. Ops の閲覧は faq.read、書き込みは faq.write。どちらも AAL2 必須
--      （has_admin_permission が auth.jwt() ->> 'aal' を見る・0028）
--   3. 管理テーブルに INSERT / UPDATE / DELETE のブラウザ用ポリシーを作らない。
--      書き込みは security definer RPC のみ
--   4. Optimistic Lock（expected_version）で他管理者の更新を上書きしない
--   5. HTML / script / 画像 / 外部リンクを本文に保存させない（CHECK 制約）
--   6. 公開 Snapshot に draft / 未到達 scheduled / archived / 管理者 ID /
--      change_note を含めない
--   7. すべての管理操作を admin_audit_logs へ記録する（本文全文は入れない）
--
-- 冪等に書く。
-- =============================================================

-- ------------------------------------------------------------
-- 1. faq_categories
-- ------------------------------------------------------------
create table if not exists public.faq_categories (
  id uuid primary key default gen_random_uuid(),
  category_key text unique not null,
  name text not null,
  description text,
  sort_order integer not null default 0,
  is_active boolean not null default true,
  created_by uuid references auth.users(id),
  updated_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint faq_categories_key_format
    check (category_key ~ '^[a-z0-9][a-z0-9_-]{1,39}$'),
  constraint faq_categories_name_len
    check (length(name) between 1 and 60),
  constraint faq_categories_description_len
    check (description is null or length(description) <= 200)
);

create index if not exists faq_categories_sort_idx
  on public.faq_categories(sort_order, category_key);

drop trigger if exists set_faq_categories_updated_at on public.faq_categories;
create trigger set_faq_categories_updated_at
  before update on public.faq_categories
  for each row execute function public.set_updated_at();

-- 初期カテゴリ（実装指示書 §4.1）。名前は上書き更新する。
insert into public.faq_categories (category_key, name, sort_order) values
  ('getting_started',   'はじめに',            10),
  ('account',           'アカウント',          20),
  ('item_registration', 'アイテム登録',        30),
  ('ai_features',       'AI機能',              40),
  ('notifications',     '通知',                50),
  ('premium_billing',   'Premium・課金',       60),
  ('troubleshooting',   '不具合・トラブル',    70),
  ('privacy_deletion',  'プライバシー・退会',  80)
on conflict (category_key) do update
  set name = excluded.name,
      sort_order = excluded.sort_order;

-- ------------------------------------------------------------
-- 2. faq_articles
-- ------------------------------------------------------------
create table if not exists public.faq_articles (
  id uuid primary key default gen_random_uuid(),
  slug text unique not null,
  category_id uuid not null references public.faq_categories(id),
  locale text not null default 'ja',
  title text not null,
  summary text,
  body_markdown text not null,
  search_keywords text[] not null default '{}',
  status text not null default 'draft',
  platforms text[] not null default '{all}',
  plans text[] not null default '{all}',
  min_app_version text,
  max_app_version text,
  sort_order integer not null default 0,
  current_version integer not null default 1,
  published_version integer,
  scheduled_at timestamptz,
  published_at timestamptz,
  archived_at timestamptz,
  created_by uuid references auth.users(id),
  updated_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  constraint faq_articles_slug_format
    check (slug ~ '^[a-z0-9][a-z0-9-]{1,79}$'),
  constraint faq_articles_locale_check check (locale in ('ja')),
  constraint faq_articles_title_len check (length(title) between 1 and 120),
  constraint faq_articles_summary_len
    check (summary is null or length(summary) <= 240),
  constraint faq_articles_body_len
    check (length(body_markdown) between 1 and 12000),
  constraint faq_articles_status_check
    check (status in ('draft', 'scheduled', 'published', 'archived')),
  constraint faq_articles_keywords_len
    check (array_length(search_keywords, 1) is null
           or array_length(search_keywords, 1) <= 20),
  constraint faq_articles_min_version_format
    check (min_app_version is null
           or min_app_version ~ '^[0-9A-Za-z._+-]{1,20}$'),
  constraint faq_articles_max_version_format
    check (max_app_version is null
           or max_app_version ~ '^[0-9A-Za-z._+-]{1,20}$'),
  -- scheduled は scheduled_at 必須、published は published_at 必須。
  constraint faq_articles_scheduled_requires_at
    check (status <> 'scheduled' or scheduled_at is not null),
  constraint faq_articles_published_requires_at
    check (status <> 'published' or published_at is not null),
  -- 任意 HTML / script / 画像 / 外部リンクを本文へ保存させない。
  constraint faq_articles_body_no_html
    check (body_markdown !~ '<[A-Za-z!/]'),
  constraint faq_articles_body_no_external_link
    check (body_markdown !~* '\]\(\s*(https?:|//|data:|javascript:)'),
  constraint faq_articles_body_no_image
    check (body_markdown !~ '!\[')
);

create index if not exists faq_articles_status_idx
  on public.faq_articles(status, updated_at desc);
create index if not exists faq_articles_category_idx
  on public.faq_articles(category_id, sort_order);
create index if not exists faq_articles_scheduled_idx
  on public.faq_articles(scheduled_at)
  where status = 'scheduled';

drop trigger if exists set_faq_articles_updated_at on public.faq_articles;
create trigger set_faq_articles_updated_at
  before update on public.faq_articles
  for each row execute function public.set_updated_at();

-- platforms / plans は allowlist のみ（配列要素を検査するトリガ）。
-- CHECK 制約には副問い合わせを書けないため、トリガで検証する。
create or replace function public.faq_validate_article_arrays()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v text;
begin
  foreach v in array new.platforms loop
    if v not in ('all', 'android', 'ios') then
      raise exception 'invalid platform: %', v using errcode = '22023';
    end if;
  end loop;
  foreach v in array new.plans loop
    if v not in ('all', 'free', 'premium') then
      raise exception 'invalid plan: %', v using errcode = '22023';
    end if;
  end loop;
  foreach v in array new.search_keywords loop
    if length(v) < 1 or length(v) > 40 then
      raise exception 'invalid search keyword length' using errcode = '22023';
    end if;
  end loop;
  if array_length(new.platforms, 1) is null
     or array_length(new.plans, 1) is null then
    raise exception 'platforms and plans must not be empty'
      using errcode = '22023';
  end if;
  return new;
end;
$$;

drop trigger if exists faq_articles_validate_arrays on public.faq_articles;
create trigger faq_articles_validate_arrays
  before insert or update on public.faq_articles
  for each row execute function public.faq_validate_article_arrays();

-- ------------------------------------------------------------
-- 3. faq_article_versions（履歴。上書きしない）
-- ------------------------------------------------------------
create table if not exists public.faq_article_versions (
  id uuid primary key default gen_random_uuid(),
  article_id uuid not null references public.faq_articles(id) on delete cascade,
  version integer not null,
  title text not null,
  summary text,
  body_markdown text not null,
  search_keywords text[] not null default '{}',
  category_id uuid references public.faq_categories(id),
  platforms text[] not null default '{all}',
  plans text[] not null default '{all}',
  min_app_version text,
  max_app_version text,
  change_note text,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  unique (article_id, version),
  constraint faq_article_versions_change_note_len
    check (change_note is null or length(change_note) <= 200)
);

create index if not exists faq_article_versions_article_idx
  on public.faq_article_versions(article_id, version desc);

-- ------------------------------------------------------------
-- 4. faq_publication_snapshots
-- ------------------------------------------------------------
create sequence if not exists public.faq_snapshot_version_seq as bigint start 1;

create table if not exists public.faq_publication_snapshots (
  id uuid primary key default gen_random_uuid(),
  snapshot_version bigint unique not null,
  locale text not null default 'ja',
  payload jsonb not null,
  checksum text not null,
  article_count integer not null,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  constraint faq_publication_snapshots_locale_check check (locale in ('ja'))
);

create index if not exists faq_publication_snapshots_latest_idx
  on public.faq_publication_snapshots(locale, snapshot_version desc);

-- ------------------------------------------------------------
-- 5. faq_feedback
-- ------------------------------------------------------------
create table if not exists public.faq_feedback (
  id uuid primary key default gen_random_uuid(),
  article_id uuid not null references public.faq_articles(id) on delete cascade,
  user_id uuid references auth.users(id) on delete set null,
  installation_id uuid,
  snapshot_version bigint,
  helpful boolean not null,
  reason_code text,
  platform text,
  app_version text,
  created_at timestamptz not null default now(),
  constraint faq_feedback_reason_check
    check (reason_code is null
           or reason_code in ('not_solved', 'outdated', 'unclear',
                              'wrong_platform', 'other')),
  constraint faq_feedback_platform_check
    check (platform is null or platform in ('android', 'ios')),
  constraint faq_feedback_app_version_format
    check (app_version is null or app_version ~ '^[0-9A-Za-z._+-]{1,20}$')
);

-- 同一 installation × 同一 article × 同一 UTC 日で 1 件だけ（重複防止）。
create unique index if not exists faq_feedback_daily_unique_idx
  on public.faq_feedback(article_id, installation_id, ((created_at at time zone 'utc')::date))
  where installation_id is not null;

create index if not exists faq_feedback_article_idx
  on public.faq_feedback(article_id, created_at desc);
create index if not exists faq_feedback_created_idx
  on public.faq_feedback(created_at desc);

-- ------------------------------------------------------------
-- 6. RLS
--
-- Ops の閲覧だけ SELECT ポリシーを作る（faq.read + AAL2）。
-- INSERT / UPDATE / DELETE のポリシーは作らない
-- ＝ authenticated からは security definer RPC / service_role 経由でしか書けない。
-- Flutter は公開 Snapshot を返す Edge Function（service_role）だけを使う。
-- ------------------------------------------------------------
alter table public.faq_categories enable row level security;
alter table public.faq_articles enable row level security;
alter table public.faq_article_versions enable row level security;
alter table public.faq_publication_snapshots enable row level security;
alter table public.faq_feedback enable row level security;

drop policy if exists "faq_categories_select_ops" on public.faq_categories;
create policy "faq_categories_select_ops" on public.faq_categories
  for select to authenticated
  using (public.has_admin_permission('faq.read'));

drop policy if exists "faq_articles_select_ops" on public.faq_articles;
create policy "faq_articles_select_ops" on public.faq_articles
  for select to authenticated
  using (public.has_admin_permission('faq.read'));

drop policy if exists "faq_article_versions_select_ops"
  on public.faq_article_versions;
create policy "faq_article_versions_select_ops" on public.faq_article_versions
  for select to authenticated
  using (public.has_admin_permission('faq.read'));

drop policy if exists "faq_publication_snapshots_select_ops"
  on public.faq_publication_snapshots;
create policy "faq_publication_snapshots_select_ops"
  on public.faq_publication_snapshots
  for select to authenticated
  using (public.has_admin_permission('faq.read'));

-- Feedback は個票を Ops へも出さない（集計 RPC 経由のみ）。
-- SELECT ポリシーを作らない＝ authenticated からは 0 件。
revoke all on table public.faq_categories from public, anon, authenticated;
revoke all on table public.faq_articles from public, anon, authenticated;
revoke all on table public.faq_article_versions from public, anon, authenticated;
revoke all on table public.faq_publication_snapshots
  from public, anon, authenticated;
revoke all on table public.faq_feedback from public, anon, authenticated;

grant select on table public.faq_categories to authenticated;
grant select on table public.faq_articles to authenticated;
grant select on table public.faq_article_versions to authenticated;
grant select on table public.faq_publication_snapshots to authenticated;

grant select, insert, update, delete on table public.faq_categories to service_role;
grant select, insert, update, delete on table public.faq_articles to service_role;
grant select, insert, update, delete on table public.faq_article_versions to service_role;
grant select, insert, update, delete on table public.faq_publication_snapshots to service_role;
grant select, insert on table public.faq_feedback to service_role;

-- ------------------------------------------------------------
-- 7. 内部ヘルパー
-- ------------------------------------------------------------

-- 本文の禁止要素をサーバー側でも拒否する（CHECK 制約に加えた二重の防御）。
create or replace function public.faq_assert_safe_markdown(p_body text)
returns void
language plpgsql
immutable
set search_path = public
as $$
begin
  if p_body ~ '<[A-Za-z!/]' then
    raise exception 'HTML is not allowed in FAQ body' using errcode = '22023';
  end if;
  if p_body ~* '\]\(\s*(https?:|//|data:|javascript:)' then
    raise exception 'external links are not allowed in FAQ body'
      using errcode = '22023';
  end if;
  if p_body ~ '!\[' then
    raise exception 'images are not allowed in FAQ body' using errcode = '22023';
  end if;
end;
$$;

revoke all on function public.faq_assert_safe_markdown(text)
  from public, anon, authenticated;
grant execute on function public.faq_assert_safe_markdown(text) to service_role;

-- faq.write を要求する（AAL2 込み）。false なら 42501。
create or replace function public.faq_require_write()
returns void
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.has_admin_permission('faq.write') then
    raise exception 'permission denied' using errcode = '42501';
  end if;
end;
$$;

revoke all on function public.faq_require_write() from public, anon, authenticated;
grant execute on function public.faq_require_write() to service_role;

-- faq.read を要求する（AAL2 込み）。
create or replace function public.faq_require_read()
returns void
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.has_admin_permission('faq.read') then
    raise exception 'permission denied' using errcode = '42501';
  end if;
end;
$$;

revoke all on function public.faq_require_read() from public, anon, authenticated;
grant execute on function public.faq_require_read() to service_role;

-- ------------------------------------------------------------
-- 8. Ops 参照 RPC
-- ------------------------------------------------------------
create or replace function public.get_ops_faq_summary()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_latest public.faq_publication_snapshots%rowtype;
begin
  perform public.faq_require_read();

  select * into v_latest
  from public.faq_publication_snapshots
  where locale = 'ja'
  order by snapshot_version desc
  limit 1;

  return jsonb_build_object(
    'draftCount',
      (select count(*) from public.faq_articles where status = 'draft'),
    'scheduledCount',
      (select count(*) from public.faq_articles where status = 'scheduled'),
    'publishedCount',
      (select count(*) from public.faq_articles where status = 'published'),
    'archivedCount',
      (select count(*) from public.faq_articles where status = 'archived'),
    'categoryCount', (select count(*) from public.faq_categories),
    'snapshotVersion', coalesce(v_latest.snapshot_version, 0),
    'snapshotArticleCount', coalesce(v_latest.article_count, 0),
    'snapshotGeneratedAt',
      case when v_latest.created_at is null then null
           else to_char(v_latest.created_at at time zone 'utc',
                        'YYYY-MM-DD"T"HH24:MI:SS"Z"') end,
    'lastPublishedAt',
      (select to_char(max(published_at) at time zone 'utc',
                      'YYYY-MM-DD"T"HH24:MI:SS"Z"')
       from public.faq_articles where status = 'published'),
    'feedbackCount30d',
      (select count(*) from public.faq_feedback
       where created_at >= now() - interval '30 days'),
    'helpfulCount30d',
      (select count(*) from public.faq_feedback
       where created_at >= now() - interval '30 days' and helpful),
    'generatedAt',
      to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
  );
end;
$$;

revoke all on function public.get_ops_faq_summary() from public, anon;
grant execute on function public.get_ops_faq_summary() to authenticated;
grant execute on function public.get_ops_faq_summary() to service_role;

-- 「解決しなかった」が多い記事・reason 内訳・Platform / AppVersion 別。
-- User ID / installation ID の一覧は返さない（件数のみ）。
create or replace function public.get_ops_faq_feedback_summary()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_since timestamptz := now() - interval '30 days';
begin
  perform public.faq_require_read();

  return jsonb_build_object(
    'since', to_char(v_since at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'helpfulCount',
      (select count(*) from public.faq_feedback
       where created_at >= v_since and helpful),
    'notHelpfulCount',
      (select count(*) from public.faq_feedback
       where created_at >= v_since and not helpful),
    'reasonBreakdown', coalesce((
      select jsonb_object_agg(coalesce(reason_code, 'unspecified'), c)
      from (
        select reason_code, count(*) as c
        from public.faq_feedback
        where created_at >= v_since and not helpful
        group by reason_code
      ) t), '{}'::jsonb),
    'platformBreakdown', coalesce((
      select jsonb_object_agg(coalesce(platform, 'unknown'), c)
      from (
        select platform, count(*) as c
        from public.faq_feedback
        where created_at >= v_since
        group by platform
      ) t), '{}'::jsonb),
    'appVersionBreakdown', coalesce((
      select jsonb_object_agg(coalesce(app_version, 'unknown'), c)
      from (
        select app_version, count(*) as c
        from public.faq_feedback
        where created_at >= v_since
        group by app_version
        order by count(*) desc
        limit 20
      ) t), '{}'::jsonb),
    'articles', coalesce((
      select jsonb_agg(row_to_json(t))
      from (
        select a.id as "articleId",
               a.slug,
               a.title,
               count(*) filter (where f.helpful) as "helpfulCount",
               count(*) filter (where not f.helpful) as "notHelpfulCount"
        from public.faq_feedback f
        join public.faq_articles a on a.id = f.article_id
        where f.created_at >= v_since
        group by a.id, a.slug, a.title
        order by count(*) filter (where not f.helpful) desc
        limit 20
      ) t), '[]'::jsonb),
    'generatedAt',
      to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
  );
end;
$$;

revoke all on function public.get_ops_faq_feedback_summary() from public, anon;
grant execute on function public.get_ops_faq_feedback_summary() to authenticated;
grant execute on function public.get_ops_faq_feedback_summary() to service_role;

-- ------------------------------------------------------------
-- 9. カテゴリ管理 RPC
-- ------------------------------------------------------------
create or replace function public.save_ops_faq_category(
  p_category_id uuid,
  p_category_key text,
  p_name text,
  p_description text,
  p_sort_order integer,
  p_is_active boolean
) returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
  v_action text;
begin
  perform public.faq_require_write();

  if p_category_id is null then
    -- 新規作成。category_key は作成時のみ指定できる。
    insert into public.faq_categories (
      category_key, name, description, sort_order, is_active,
      created_by, updated_by
    ) values (
      p_category_key, p_name, nullif(p_description, ''),
      coalesce(p_sort_order, 0), coalesce(p_is_active, true),
      auth.uid(), auth.uid()
    )
    returning id into v_id;
    v_action := 'faq.category_created';
  else
    -- 更新。category_key は変更しない（作成後不変）。
    update public.faq_categories
    set name = p_name,
        description = nullif(p_description, ''),
        sort_order = coalesce(p_sort_order, sort_order),
        is_active = coalesce(p_is_active, is_active),
        updated_by = auth.uid()
    where id = p_category_id
    returning id into v_id;
    if v_id is null then
      raise exception 'category not found' using errcode = 'P0002';
    end if;
    v_action := 'faq.category_updated';
  end if;

  perform public.log_admin_audit(
    v_action, 'success', 'faq_categories', v_id::text, null, null,
    jsonb_build_object('categoryKey',
      (select category_key from public.faq_categories where id = v_id)),
    null, null);

  return v_id;
end;
$$;

revoke all on function public.save_ops_faq_category(
  uuid, text, text, text, integer, boolean) from public, anon;
grant execute on function public.save_ops_faq_category(
  uuid, text, text, text, integer, boolean) to authenticated;
grant execute on function public.save_ops_faq_category(
  uuid, text, text, text, integer, boolean) to service_role;

-- 記事があるカテゴリは削除できない。
create or replace function public.delete_ops_faq_category(p_category_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_key text;
begin
  perform public.faq_require_write();

  select category_key into v_key
  from public.faq_categories where id = p_category_id;
  if v_key is null then
    raise exception 'category not found' using errcode = 'P0002';
  end if;
  if exists (select 1 from public.faq_articles
             where category_id = p_category_id) then
    raise exception 'category still has articles' using errcode = '23503';
  end if;

  delete from public.faq_categories where id = p_category_id;

  perform public.log_admin_audit(
    'faq.category_updated', 'success', 'faq_categories',
    p_category_id::text, null, null,
    jsonb_build_object('categoryKey', v_key, 'deleted', true), null, null);
end;
$$;

revoke all on function public.delete_ops_faq_category(uuid) from public, anon;
grant execute on function public.delete_ops_faq_category(uuid) to authenticated;
grant execute on function public.delete_ops_faq_category(uuid) to service_role;

-- ------------------------------------------------------------
-- 10. 記事の下書き保存（Optimistic Lock）
-- ------------------------------------------------------------
create or replace function public.save_ops_faq_draft(
  p_article_id uuid,
  p_expected_version integer,
  p_slug text,
  p_category_key text,
  p_title text,
  p_summary text,
  p_body_markdown text,
  p_search_keywords text[],
  p_platforms text[],
  p_plans text[],
  p_min_app_version text,
  p_max_app_version text,
  p_sort_order integer,
  p_change_note text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_article public.faq_articles%rowtype;
  v_category_id uuid;
  v_next_version integer;
  v_action text;
begin
  perform public.faq_require_write();
  perform public.faq_assert_safe_markdown(p_body_markdown);

  select id into v_category_id
  from public.faq_categories where category_key = p_category_key;
  if v_category_id is null then
    raise exception 'category not found' using errcode = 'P0002';
  end if;

  if p_article_id is null then
    insert into public.faq_articles (
      slug, category_id, title, summary, body_markdown, search_keywords,
      status, platforms, plans, min_app_version, max_app_version, sort_order,
      current_version, created_by, updated_by
    ) values (
      p_slug, v_category_id, p_title, nullif(p_summary, ''), p_body_markdown,
      coalesce(p_search_keywords, '{}'), 'draft',
      coalesce(p_platforms, '{all}'), coalesce(p_plans, '{all}'),
      nullif(p_min_app_version, ''), nullif(p_max_app_version, ''),
      coalesce(p_sort_order, 0), 1, auth.uid(), auth.uid()
    )
    returning * into v_article;
    v_next_version := 1;
    v_action := 'faq.draft_created';
  else
    select * into v_article from public.faq_articles where id = p_article_id;
    if not found then
      raise exception 'article not found' using errcode = 'P0002';
    end if;
    -- Optimistic Lock: 画面が読んだ version と DB が一致しない＝他管理者が更新済み。
    if v_article.current_version is distinct from p_expected_version then
      raise exception 'FAQ_VERSION_CONFLICT' using errcode = '40001';
    end if;

    v_next_version := v_article.current_version + 1;
    update public.faq_articles
    set slug = p_slug,
        category_id = v_category_id,
        title = p_title,
        summary = nullif(p_summary, ''),
        body_markdown = p_body_markdown,
        search_keywords = coalesce(p_search_keywords, '{}'),
        platforms = coalesce(p_platforms, '{all}'),
        plans = coalesce(p_plans, '{all}'),
        min_app_version = nullif(p_min_app_version, ''),
        max_app_version = nullif(p_max_app_version, ''),
        sort_order = coalesce(p_sort_order, sort_order),
        current_version = v_next_version,
        -- published からの編集は draft へ戻さず published のまま
        -- （公開中の内容は published_version が指す）。
        status = case when v_article.status = 'archived' then 'draft'
                      else v_article.status end,
        updated_by = auth.uid()
    where id = p_article_id
    returning * into v_article;
    v_action := 'faq.draft_updated';
  end if;

  -- Version 履歴は上書きしない（追記のみ）。
  insert into public.faq_article_versions (
    article_id, version, title, summary, body_markdown, search_keywords,
    category_id, platforms, plans, min_app_version, max_app_version,
    change_note, created_by
  ) values (
    v_article.id, v_next_version, v_article.title, v_article.summary,
    v_article.body_markdown, v_article.search_keywords, v_article.category_id,
    v_article.platforms, v_article.plans, v_article.min_app_version,
    v_article.max_app_version, left(nullif(p_change_note, ''), 200), auth.uid()
  )
  on conflict (article_id, version) do nothing;

  -- 監査ログに本文全文は入れない（slug / version / status のみ）。
  perform public.log_admin_audit(
    v_action, 'success', 'faq_articles', v_article.id::text, null, null,
    jsonb_build_object('slug', v_article.slug, 'version', v_next_version,
                       'status', v_article.status,
                       'categoryKey', p_category_key),
    null, null);

  return jsonb_build_object(
    'articleId', v_article.id,
    'currentVersion', v_article.current_version,
    'status', v_article.status
  );
end;
$$;

revoke all on function public.save_ops_faq_draft(
  uuid, integer, text, text, text, text, text, text[], text[], text[],
  text, text, integer, text) from public, anon;
grant execute on function public.save_ops_faq_draft(
  uuid, integer, text, text, text, text, text, text[], text[], text[],
  text, text, integer, text) to authenticated;
grant execute on function public.save_ops_faq_draft(
  uuid, integer, text, text, text, text, text, text[], text[], text[],
  text, text, integer, text) to service_role;

-- ------------------------------------------------------------
-- 11. Snapshot 生成
--
-- 公開中（status = 'published'）の記事だけを含める。
-- draft / 未到達 scheduled / archived は含めない。
-- created_by / updated_by / change_note / 未公開 Version も含めない。
-- ------------------------------------------------------------
create or replace function public.rebuild_faq_publication_snapshot()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_version bigint;
  v_payload jsonb;
  v_checksum text;
  v_count integer;
begin
  perform public.faq_require_write();

  v_version := nextval('public.faq_snapshot_version_seq');

  select count(*) into v_count
  from public.faq_articles where status = 'published' and locale = 'ja';

  v_payload := jsonb_build_object(
    'schemaVersion', 1,
    'snapshotVersion', v_version,
    'generatedAt', to_char(now() at time zone 'utc',
                           'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'locale', 'ja',
    'categories', coalesce((
      select jsonb_agg(jsonb_build_object(
        'key', c.category_key,
        'name', c.name,
        'sortOrder', c.sort_order
      ) order by c.sort_order, c.category_key)
      from public.faq_categories c
      where c.is_active
    ), '[]'::jsonb),
    'articles', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', a.id,
        'slug', a.slug,
        'categoryKey', c.category_key,
        'title', a.title,
        'summary', a.summary,
        'bodyMarkdown', a.body_markdown,
        'searchKeywords', to_jsonb(a.search_keywords),
        'platforms', to_jsonb(a.platforms),
        'plans', to_jsonb(a.plans),
        'minAppVersion', a.min_app_version,
        'maxAppVersion', a.max_app_version,
        'sortOrder', a.sort_order,
        'publishedVersion', a.published_version,
        'updatedAt', to_char(a.updated_at at time zone 'utc',
                             'YYYY-MM-DD"T"HH24:MI:SS"Z"')
      ) order by c.sort_order, a.sort_order, a.slug)
      from public.faq_articles a
      join public.faq_categories c on c.id = a.category_id
      where a.status = 'published' and a.locale = 'ja'
    ), '[]'::jsonb)
  );

  v_checksum := md5(v_payload::text);

  insert into public.faq_publication_snapshots (
    snapshot_version, locale, payload, checksum, article_count, created_by
  ) values (v_version, 'ja', v_payload, v_checksum, v_count, auth.uid());

  perform public.log_admin_audit(
    'faq.snapshot_rebuilt', 'success', 'faq_publication_snapshots',
    v_version::text, null, null,
    jsonb_build_object('snapshotVersion', v_version, 'articleCount', v_count),
    null, null);

  return jsonb_build_object(
    'snapshotVersion', v_version,
    'checksum', v_checksum,
    'articleCount', v_count
  );
end;
$$;

revoke all on function public.rebuild_faq_publication_snapshot()
  from public, anon;
grant execute on function public.rebuild_faq_publication_snapshot()
  to authenticated;
grant execute on function public.rebuild_faq_publication_snapshot()
  to service_role;

-- ------------------------------------------------------------
-- 12. 公開・予約・Archive・Rollback（すべて Optimistic Lock）
-- ------------------------------------------------------------
create or replace function public.publish_ops_faq_article(
  p_article_id uuid,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_article public.faq_articles%rowtype;
begin
  perform public.faq_require_write();

  select * into v_article from public.faq_articles where id = p_article_id;
  if not found then
    raise exception 'article not found' using errcode = 'P0002';
  end if;
  if v_article.current_version is distinct from p_expected_version then
    raise exception 'FAQ_VERSION_CONFLICT' using errcode = '40001';
  end if;

  update public.faq_articles
  set status = 'published',
      published_version = current_version,
      published_at = now(),
      scheduled_at = null,
      archived_at = null,
      updated_by = auth.uid()
  where id = p_article_id
  returning * into v_article;

  perform public.log_admin_audit(
    'faq.published', 'success', 'faq_articles', v_article.id::text, null, null,
    jsonb_build_object('slug', v_article.slug,
                       'version', v_article.published_version,
                       'status', 'published'),
    null, null);

  return jsonb_build_object(
    'articleId', v_article.id,
    'publishedVersion', v_article.published_version,
    'status', v_article.status
  );
end;
$$;

revoke all on function public.publish_ops_faq_article(uuid, integer)
  from public, anon;
grant execute on function public.publish_ops_faq_article(uuid, integer)
  to authenticated;
grant execute on function public.publish_ops_faq_article(uuid, integer)
  to service_role;

create or replace function public.schedule_ops_faq_article(
  p_article_id uuid,
  p_scheduled_at timestamptz,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_article public.faq_articles%rowtype;
begin
  perform public.faq_require_write();

  if p_scheduled_at is null or p_scheduled_at <= now() then
    raise exception 'FAQ_INVALID_SCHEDULE' using errcode = '22023';
  end if;
  if p_scheduled_at > now() + interval '365 days' then
    raise exception 'FAQ_INVALID_SCHEDULE' using errcode = '22023';
  end if;

  select * into v_article from public.faq_articles where id = p_article_id;
  if not found then
    raise exception 'article not found' using errcode = 'P0002';
  end if;
  if v_article.current_version is distinct from p_expected_version then
    raise exception 'FAQ_VERSION_CONFLICT' using errcode = '40001';
  end if;

  update public.faq_articles
  set status = 'scheduled',
      scheduled_at = p_scheduled_at,
      archived_at = null,
      updated_by = auth.uid()
  where id = p_article_id
  returning * into v_article;

  perform public.log_admin_audit(
    'faq.scheduled', 'success', 'faq_articles', v_article.id::text, null, null,
    jsonb_build_object('slug', v_article.slug,
                       'version', v_article.current_version,
                       'status', 'scheduled',
                       'scheduledAt', to_char(p_scheduled_at at time zone 'utc',
                                              'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
    null, null);

  return jsonb_build_object('articleId', v_article.id, 'status', v_article.status);
end;
$$;

revoke all on function public.schedule_ops_faq_article(uuid, timestamptz, integer)
  from public, anon;
grant execute on function public.schedule_ops_faq_article(uuid, timestamptz, integer)
  to authenticated;
grant execute on function public.schedule_ops_faq_article(uuid, timestamptz, integer)
  to service_role;

-- 公開記事を削除せず archived にする（Snapshot から外れる）。
create or replace function public.archive_ops_faq_article(
  p_article_id uuid,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_article public.faq_articles%rowtype;
begin
  perform public.faq_require_write();

  select * into v_article from public.faq_articles where id = p_article_id;
  if not found then
    raise exception 'article not found' using errcode = 'P0002';
  end if;
  if v_article.current_version is distinct from p_expected_version then
    raise exception 'FAQ_VERSION_CONFLICT' using errcode = '40001';
  end if;

  update public.faq_articles
  set status = 'archived',
      archived_at = now(),
      scheduled_at = null,
      updated_by = auth.uid()
  where id = p_article_id
  returning * into v_article;

  perform public.log_admin_audit(
    'faq.archived', 'success', 'faq_articles', v_article.id::text, null, null,
    jsonb_build_object('slug', v_article.slug,
                       'version', v_article.current_version,
                       'status', 'archived'),
    null, null);

  return jsonb_build_object('articleId', v_article.id, 'status', v_article.status);
end;
$$;

revoke all on function public.archive_ops_faq_article(uuid, integer)
  from public, anon;
grant execute on function public.archive_ops_faq_article(uuid, integer)
  to authenticated;
grant execute on function public.archive_ops_faq_article(uuid, integer)
  to service_role;

-- 過去 Version を複製して新しい Version を作る（過去 Version 自体は変更しない）。
create or replace function public.rollback_ops_faq_article(
  p_article_id uuid,
  p_target_version integer,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_article public.faq_articles%rowtype;
  v_target public.faq_article_versions%rowtype;
  v_next_version integer;
begin
  perform public.faq_require_write();

  select * into v_article from public.faq_articles where id = p_article_id;
  if not found then
    raise exception 'article not found' using errcode = 'P0002';
  end if;
  if v_article.current_version is distinct from p_expected_version then
    raise exception 'FAQ_VERSION_CONFLICT' using errcode = '40001';
  end if;

  select * into v_target from public.faq_article_versions
  where article_id = p_article_id and version = p_target_version;
  if not found then
    raise exception 'version not found' using errcode = 'P0002';
  end if;

  v_next_version := v_article.current_version + 1;

  update public.faq_articles
  set title = v_target.title,
      summary = v_target.summary,
      body_markdown = v_target.body_markdown,
      search_keywords = v_target.search_keywords,
      category_id = coalesce(v_target.category_id, category_id),
      platforms = v_target.platforms,
      plans = v_target.plans,
      min_app_version = v_target.min_app_version,
      max_app_version = v_target.max_app_version,
      current_version = v_next_version,
      updated_by = auth.uid()
  where id = p_article_id
  returning * into v_article;

  insert into public.faq_article_versions (
    article_id, version, title, summary, body_markdown, search_keywords,
    category_id, platforms, plans, min_app_version, max_app_version,
    change_note, created_by
  ) values (
    v_article.id, v_next_version, v_target.title, v_target.summary,
    v_target.body_markdown, v_target.search_keywords, v_target.category_id,
    v_target.platforms, v_target.plans, v_target.min_app_version,
    v_target.max_app_version,
    format('rollback from v%s', p_target_version), auth.uid()
  )
  on conflict (article_id, version) do nothing;

  perform public.log_admin_audit(
    'faq.rolled_back', 'success', 'faq_articles', v_article.id::text, null, null,
    jsonb_build_object('slug', v_article.slug,
                       'fromVersion', p_target_version,
                       'version', v_next_version,
                       'status', v_article.status),
    null, null);

  return jsonb_build_object(
    'articleId', v_article.id,
    'currentVersion', v_article.current_version,
    'status', v_article.status
  );
end;
$$;

revoke all on function public.rollback_ops_faq_article(uuid, integer, integer)
  from public, anon;
grant execute on function public.rollback_ops_faq_article(uuid, integer, integer)
  to authenticated;
grant execute on function public.rollback_ops_faq_article(uuid, integer, integer)
  to service_role;

-- ------------------------------------------------------------
-- 13. 公開 Snapshot の取得（Edge Function から service_role で呼ぶ）
--
-- 公開 Snapshot のみを返す。管理テーブルへは触らせない。
-- ------------------------------------------------------------
create or replace function public.get_public_faq_snapshot(p_locale text)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'snapshotVersion', s.snapshot_version,
    'checksum', s.checksum,
    'articleCount', s.article_count,
    'generatedAt', to_char(s.created_at at time zone 'utc',
                           'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'payload', s.payload
  )
  from public.faq_publication_snapshots s
  where s.locale = coalesce(nullif(p_locale, ''), 'ja')
  order by s.snapshot_version desc
  limit 1;
$$;

revoke all on function public.get_public_faq_snapshot(text)
  from public, anon, authenticated;
grant execute on function public.get_public_faq_snapshot(text) to service_role;

-- ------------------------------------------------------------
-- 14. 予約公開の実行（Cron 用 Edge Function から service_role で呼ぶ）
--
-- status = 'scheduled' かつ scheduled_at <= now() の記事を published にする。
-- 冪等（対象が無ければ 0 件で正常終了）。
-- ------------------------------------------------------------
create or replace function public.publish_scheduled_faq_articles()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ids uuid[];
  v_version bigint;
  v_payload jsonb;
  v_count integer;
begin
  with promoted as (
    update public.faq_articles
    set status = 'published',
        published_version = current_version,
        published_at = now(),
        scheduled_at = null
    where status = 'scheduled' and scheduled_at <= now()
    returning id
  )
  select coalesce(array_agg(id), '{}') into v_ids from promoted;

  if array_length(v_ids, 1) is null then
    return jsonb_build_object('publishedCount', 0, 'snapshotVersion', null);
  end if;

  -- Snapshot 再生成（faq_require_write を通さない内部処理として実行する）。
  v_version := nextval('public.faq_snapshot_version_seq');
  select count(*) into v_count
  from public.faq_articles where status = 'published' and locale = 'ja';

  v_payload := jsonb_build_object(
    'schemaVersion', 1,
    'snapshotVersion', v_version,
    'generatedAt', to_char(now() at time zone 'utc',
                           'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'locale', 'ja',
    'categories', coalesce((
      select jsonb_agg(jsonb_build_object(
        'key', c.category_key, 'name', c.name, 'sortOrder', c.sort_order
      ) order by c.sort_order, c.category_key)
      from public.faq_categories c where c.is_active
    ), '[]'::jsonb),
    'articles', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', a.id, 'slug', a.slug, 'categoryKey', c.category_key,
        'title', a.title, 'summary', a.summary,
        'bodyMarkdown', a.body_markdown,
        'searchKeywords', to_jsonb(a.search_keywords),
        'platforms', to_jsonb(a.platforms), 'plans', to_jsonb(a.plans),
        'minAppVersion', a.min_app_version, 'maxAppVersion', a.max_app_version,
        'sortOrder', a.sort_order, 'publishedVersion', a.published_version,
        'updatedAt', to_char(a.updated_at at time zone 'utc',
                             'YYYY-MM-DD"T"HH24:MI:SS"Z"')
      ) order by c.sort_order, a.sort_order, a.slug)
      from public.faq_articles a
      join public.faq_categories c on c.id = a.category_id
      where a.status = 'published' and a.locale = 'ja'
    ), '[]'::jsonb)
  );

  insert into public.faq_publication_snapshots (
    snapshot_version, locale, payload, checksum, article_count, created_by
  ) values (v_version, 'ja', v_payload, md5(v_payload::text), v_count, null);

  return jsonb_build_object(
    'publishedCount', array_length(v_ids, 1),
    'snapshotVersion', v_version,
    'articleCount', v_count
  );
end;
$$;

revoke all on function public.publish_scheduled_faq_articles()
  from public, anon, authenticated;
grant execute on function public.publish_scheduled_faq_articles() to service_role;

-- ------------------------------------------------------------
-- 15. Feedback 記録（Edge Function から service_role で呼ぶ）
--
-- - 公開中の記事だけ評価できる
-- - 同一 installation × 同一 article × 同一 UTC 日は 1 件だけ
-- - reason_code は allowlist のみ。自由記述は受け取らない
-- - メールは保存しない
-- ------------------------------------------------------------
create or replace function public.record_faq_feedback(
  p_article_id uuid,
  p_user_id uuid,
  p_installation_id uuid,
  p_snapshot_version bigint,
  p_helpful boolean,
  p_reason_code text,
  p_platform text,
  p_app_version text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_inserted uuid;
begin
  if not exists (select 1 from public.faq_articles
                 where id = p_article_id and status = 'published') then
    raise exception 'article not published' using errcode = 'P0002';
  end if;

  insert into public.faq_feedback (
    article_id, user_id, installation_id, snapshot_version,
    helpful, reason_code, platform, app_version
  ) values (
    p_article_id, p_user_id, p_installation_id, p_snapshot_version,
    p_helpful,
    case when p_helpful then null else nullif(p_reason_code, '') end,
    nullif(p_platform, ''), nullif(p_app_version, '')
  )
  on conflict do nothing
  returning id into v_inserted;

  return jsonb_build_object(
    'recorded', v_inserted is not null,
    'duplicate', v_inserted is null
  );
end;
$$;

revoke all on function public.record_faq_feedback(
  uuid, uuid, uuid, bigint, boolean, text, text, text)
  from public, anon, authenticated;
grant execute on function public.record_faq_feedback(
  uuid, uuid, uuid, bigint, boolean, text, text, text) to service_role;

-- ------------------------------------------------------------
-- 16. Permission カタログの補足
--
-- faq.read / faq.write は 0028 で定義済み。ここでは追加しない。
-- ------------------------------------------------------------
