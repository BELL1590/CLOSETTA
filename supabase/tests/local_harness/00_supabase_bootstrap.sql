-- =============================================================
-- CLOSETTA ローカル検証ハーネス: Supabase 相当の初期状態を再現する
--
-- Docker が使えない環境で `supabase db reset` と同じ「空 DB へ
-- 0001〜 を Fresh 適用する」状態を作るためだけのファイル。
-- **本番 / Staging へは絶対に適用しない**（supabase/migrations 配下ではない）。
--
-- 出典（実測ではなく推測にしないため、実物の定義から写している）:
--   - supabase/postgres
--     migrations/db/init-scripts/00000000000000-initial-schema.sql
--   - supabase CLI 2.112.0 に埋め込まれた revoke-api-privileges.sql
--     （`alter default privileges for role postgres in schema public ...`）
--     → migration を流す Role / Default ACL の Owner Role が postgres である根拠
-- =============================================================

-- ---------------------------------------------------------------
-- 1. Role（initial-schema.sql と同じ属性）
-- ---------------------------------------------------------------
do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'supabase_admin') then
    create role supabase_admin login superuser createdb createrole replication bypassrls;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'anon') then
    create role anon nologin noinherit;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then
    create role authenticated nologin noinherit;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then
    create role service_role nologin noinherit bypassrls;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticator') then
    create role authenticator login noinherit;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'supabase_auth_admin') then
    create role supabase_auth_admin login noinherit createrole;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'supabase_storage_admin') then
    create role supabase_storage_admin login noinherit createrole;
  end if;
end
$$;

grant anon           to authenticator;
grant authenticated  to authenticator;
grant service_role   to authenticator;
grant supabase_admin to authenticator;

-- ---------------------------------------------------------------
-- 2. Schema
-- ---------------------------------------------------------------
create schema if not exists extensions;
create schema if not exists auth    authorization supabase_auth_admin;
create schema if not exists storage authorization supabase_storage_admin;

create extension if not exists "uuid-ossp" with schema extensions;
create extension if not exists pgcrypto    with schema extensions;

grant usage on schema public     to postgres, anon, authenticated, service_role;
grant usage on schema extensions to postgres, anon, authenticated, service_role;
grant usage on schema auth       to postgres, anon, authenticated, service_role;
grant usage on schema storage    to postgres, anon, authenticated, service_role;

-- ---------------------------------------------------------------
-- 3. Default Privileges（initial-schema.sql と同じ）
--    supabase_admin 分と postgres 分の両方を作る。
--    postgres 分が「legacy table に anon/authenticated の
--    TRUNCATE / REFERENCES / TRIGGER が残る」原因になる。
-- ---------------------------------------------------------------
alter default privileges for role supabase_admin in schema public
  grant all on tables    to postgres, anon, authenticated, service_role;
alter default privileges for role supabase_admin in schema public
  grant all on functions to postgres, anon, authenticated, service_role;
alter default privileges for role supabase_admin in schema public
  grant all on sequences to postgres, anon, authenticated, service_role;

alter default privileges for role postgres in schema public
  grant all on tables    to postgres, anon, authenticated, service_role;
alter default privileges for role postgres in schema public
  grant all on functions to postgres, anon, authenticated, service_role;
alter default privileges for role postgres in schema public
  grant all on sequences to postgres, anon, authenticated, service_role;

alter role anon          set statement_timeout = '3s';
alter role authenticated set statement_timeout = '8s';
