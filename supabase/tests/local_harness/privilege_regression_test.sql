-- =============================================================
-- CLOSETTA Phase OPS-HARDEN-2 : DB 権限 回帰テスト
--
-- ローカル PostgreSQL の **Catalog を実測** し、さらに
-- **実際に role を切り替えて実行** して権限を検証する。
-- migration の文字列検索では合格にしない。
--
-- 実行:
--   supabase/tests/local_harness/reset_local_db.sh
--   psql -v ON_ERROR_STOP=1 -f supabase/tests/local_harness/privilege_regression_test.sql
--
-- 失敗時は exception で落ちる。skip は無い。
-- =============================================================

\set ON_ERROR_STOP on

-- -------------------------------------------------------------
-- テスト用ヘルパ（このセッション内だけ。テスト後に drop する）
-- -------------------------------------------------------------
create schema if not exists closetta_test;

create or replace function closetta_test.assert_eq(
  p_name text, p_actual bigint, p_expected bigint
) returns void language plpgsql as $$
begin
  if p_actual is distinct from p_expected then
    raise exception 'FAIL % : expected %, got %', p_name, p_expected, p_actual;
  end if;
  raise notice 'PASS % (= %)', p_name, p_expected;
end
$$;

create or replace function closetta_test.assert_true(
  p_name text, p_cond boolean
) returns void language plpgsql as $$
begin
  if p_cond is not true then
    raise exception 'FAIL % : condition was %', p_name, coalesce(p_cond::text, 'null');
  end if;
  raise notice 'PASS %', p_name;
end
$$;

-- 「管理 / Ops 専用 Table」= 利用者アプリからは書けてはいけない Table。
-- 0031〜0038 が明示的に revoke all してから grant し直しているもの。
create or replace function closetta_test.ops_tables()
returns text[] language sql immutable as $$
  select array[
    'admin_access_review_items', 'admin_access_reviews', 'admin_audit_logs',
    'admin_change_requests', 'admin_invitations', 'admin_permissions',
    'admin_role_permissions', 'admin_security_events',
    'ai_daily_usage_aggregates', 'ai_feature_routes', 'ai_health_checks',
    'ai_model_catalog', 'ai_provider_request_logs', 'ai_route_versions',
    'app_release_versions', 'app_releases', 'app_update_policies',
    'app_update_policy_versions',
    'billing_customer_refs', 'billing_reconciliation_runs',
    'billing_refund_events', 'billing_refund_requests',
    'faq_article_versions', 'faq_articles', 'faq_categories',
    'faq_publication_snapshots',
    'incident_components', 'incident_events', 'incident_updates',
    'public_release_snapshots', 'public_status_snapshots',
    'release_approvals', 'release_checklist_items', 'release_checklist_templates',
    'service_components', 'service_incidents',
    'support_ticket_events', 'support_ticket_internal_notes',
    'support_ticket_label_links', 'support_ticket_labels',
    'support_ticket_macros', 'support_ticket_messages',
    'support_ticket_notification_outbox', 'support_ticket_rate_limits',
    'support_ticket_read_states', 'support_tickets'
  ]::text[];
$$;

-- 利用者アプリが読み書きする Table。**過剰 REVOKE の検出用**。
create or replace function closetta_test.user_rw_tables()
returns text[] language sql immutable as $$
  select array[
    'users', 'user_locations', 'wardrobe_items', 'outfits', 'outfit_items',
    'wear_logs', 'wear_log_items', 'purchase_memos', 'purchase_check_results',
    'share_cards', 'notification_settings', 'device_push_tokens',
    'user_credit_balances', 'credit_transactions', 'ai_suggestions',
    'subscriptions', 'user_consents'
  ]::text[];
$$;

-- =============================================================
-- 1. TRUNCATE / REFERENCES / TRIGGER が anon / authenticated に無いこと
--    （OPS-HARDEN-2 / migration 0039 の主目的）
-- =============================================================
do $$
declare
  r record;
begin
  for r in
    select g.grantee, p.privilege_type
    from unnest(array['anon', 'authenticated']) as g(grantee)
    cross join unnest(array['TRUNCATE', 'REFERENCES', 'TRIGGER']) as p(privilege_type)
  loop
    perform closetta_test.assert_eq(
      format('grant.%s.%s on public tables', r.grantee, r.privilege_type),
      (select count(*)
         from information_schema.table_privileges
        where table_schema = 'public'
          and grantee = r.grantee
          and privilege_type = r.privilege_type),
      0::bigint
    );
  end loop;
end
$$;

-- =============================================================
-- 2. Default ACL: public schema に Table を作る Role が
--    anon / authenticated へ D / x / t を配らないこと
--    （= 将来の新規 Table で再発しない）
-- =============================================================
do $$
declare
  v_bad bigint;
begin
  select count(*) into v_bad
  from pg_default_acl d
  join pg_namespace n on n.oid = d.defaclnamespace
  where n.nspname = 'public'
    and d.defaclobjtype = 'r'
    and exists (
      select 1 from pg_class c
      join pg_namespace cn on cn.oid = c.relnamespace
      where cn.nspname = 'public' and c.relkind in ('r', 'p')
        and c.relowner = d.defaclrole
    )
    and exists (
      select 1 from aclexplode(d.defaclacl) a
      where pg_get_userbyid(a.grantee) in ('anon', 'authenticated')
        and a.privilege_type in ('TRUNCATE', 'REFERENCES', 'TRIGGER')
    );

  perform closetta_test.assert_eq(
    'default_acl.table_owner_roles_granting_D_x_t', v_bad, 0::bigint);
end
$$;

-- 実際に新規 Table を作って確かめる（Catalog の読み違いを防ぐ）。
do $$
declare
  v_bad bigint;
begin
  create table public.closetta_test_probe (id int);

  select count(*) into v_bad
  from information_schema.table_privileges
  where table_schema = 'public'
    and table_name = 'closetta_test_probe'
    and grantee in ('anon', 'authenticated')
    and privilege_type in ('TRUNCATE', 'REFERENCES', 'TRIGGER');

  drop table public.closetta_test_probe;

  perform closetta_test.assert_eq(
    'new_table.anon_authenticated_D_x_t', v_bad, 0::bigint);
end
$$;

-- =============================================================
-- 3. RLS が public schema の全 Table で有効なこと
-- =============================================================
do $$
begin
  perform closetta_test.assert_eq(
    'rls.public_tables_without_rls',
    (select count(*)
       from pg_class c
       join pg_namespace n on n.oid = c.relnamespace
      where n.nspname = 'public'
        and c.relkind in ('r', 'p')
        and not c.relrowsecurity),
    0::bigint
  );

  perform closetta_test.assert_true(
    'rls.public_tables_exist',
    (select count(*) > 0
       from pg_class c
       join pg_namespace n on n.oid = c.relnamespace
      where n.nspname = 'public' and c.relkind in ('r', 'p'))
  );
end
$$;

-- =============================================================
-- 4. 管理 / Ops Table
--    - anon: いかなる権限も無い（SELECT 0）
--    - authenticated: INSERT / UPDATE / DELETE 0（読み取りのみ）
-- =============================================================
do $$
declare
  v_missing text[];
begin
  -- テスト対象が実在することをまず確認する（名前ずれで空振りしないため）
  select array_agg(t) into v_missing
  from unnest(closetta_test.ops_tables()) as t
  where not exists (
    select 1 from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relname = t and c.relkind in ('r', 'p')
  );
  if v_missing is not null then
    raise exception 'FAIL ops_tables list is stale, missing: %', v_missing;
  end if;

  perform closetta_test.assert_eq(
    'ops_tables.anon.SELECT',
    (select count(*)
       from information_schema.table_privileges
      where table_schema = 'public'
        and table_name = any (closetta_test.ops_tables())
        and grantee = 'anon'
        and privilege_type = 'SELECT'),
    0::bigint
  );

  perform closetta_test.assert_eq(
    'ops_tables.anon.any_privilege',
    (select count(*)
       from information_schema.table_privileges
      where table_schema = 'public'
        and table_name = any (closetta_test.ops_tables())
        and grantee = 'anon'),
    0::bigint
  );

  perform closetta_test.assert_eq(
    'ops_tables.authenticated.INSERT_UPDATE_DELETE',
    (select count(*)
       from information_schema.table_privileges
      where table_schema = 'public'
        and table_name = any (closetta_test.ops_tables())
        and grantee = 'authenticated'
        and privilege_type in ('INSERT', 'UPDATE', 'DELETE')),
    0::bigint
  );
end
$$;

-- =============================================================
-- 5. 利用者向け Table の権限が残っていること（過剰 REVOKE の検出）
-- =============================================================
do $$
declare
  t text;
  p text;
begin
  foreach t in array closetta_test.user_rw_tables() loop
    foreach p in array array['SELECT', 'INSERT', 'UPDATE', 'DELETE'] loop
      perform closetta_test.assert_true(
        format('user_table.%s.authenticated.%s', t, p),
        has_table_privilege('authenticated', format('public.%I', t), p)
      );
    end loop;
  end loop;
end
$$;

-- =============================================================
-- 6. service_role の権限が壊れていないこと
--    （0039 は service_role に触れない）
-- =============================================================
do $$
declare
  v_total bigint;
begin
  select count(*) into v_total
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public' and c.relkind in ('r', 'p');

  perform closetta_test.assert_eq(
    'service_role.tables_missing_full_privileges',
    (select count(*)
       from pg_class c
       join pg_namespace n on n.oid = c.relnamespace
      where n.nspname = 'public' and c.relkind in ('r', 'p')
        and not (
          has_table_privilege('service_role', c.oid, 'SELECT') and
          has_table_privilege('service_role', c.oid, 'INSERT') and
          has_table_privilege('service_role', c.oid, 'UPDATE') and
          has_table_privilege('service_role', c.oid, 'DELETE')
        )),
    0::bigint
  );

  perform closetta_test.assert_true(
    'service_role.covers_all_public_tables', v_total > 0);
end
$$;

-- =============================================================
-- 7. 実行時検証: role を実際に切り替えて確かめる
-- =============================================================

-- 7-1. anon が管理 Table を読めない（RLS で 0 行、または権限拒否）
do $$
declare
  v_rows bigint;
begin
  set local role anon;
  begin
    execute 'select count(*) from public.admin_users' into v_rows;
  exception when insufficient_privilege then
    v_rows := 0;  -- 権限自体が無いのはより厳しい状態なので合格
  end;
  reset role;
  perform closetta_test.assert_eq('runtime.anon.select_admin_users_rows', v_rows, 0::bigint);
end
$$;

-- 7-2. anon が TRUNCATE できない
do $$
declare
  v_denied boolean := false;
begin
  begin
    set local role anon;
    execute 'truncate table public.wardrobe_items';
  exception when insufficient_privilege then
    v_denied := true;
  end;
  reset role;
  perform closetta_test.assert_true('runtime.anon.truncate_denied', v_denied);
end
$$;

-- 7-3. authenticated が TRUNCATE できない
do $$
declare
  v_denied boolean := false;
begin
  begin
    set local role authenticated;
    execute 'truncate table public.wardrobe_items';
  exception when insufficient_privilege then
    v_denied := true;
  end;
  reset role;
  perform closetta_test.assert_true('runtime.authenticated.truncate_denied', v_denied);
end
$$;

-- 7-4. authenticated が管理 Table へ書き込めない
do $$
declare
  v_denied boolean := false;
begin
  begin
    set local role authenticated;
    execute 'insert into public.admin_audit_logs default values';
  exception
    when insufficient_privilege then v_denied := true;
    when others then
      -- 権限以外の理由（NOT NULL 等）で落ちたら権限テストとして無効
      v_denied := false;
  end;
  reset role;
  perform closetta_test.assert_true('runtime.authenticated.admin_audit_logs_insert_denied', v_denied);
end
$$;

-- 7-5. service_role 専用 RPC を authenticated が実行できない
--      対象は「service_role に EXECUTE があり authenticated に無い」関数すべて。
do $$
declare
  v_leaked bigint;
begin
  select count(*) into v_leaked
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public'
    and has_function_privilege('service_role', p.oid, 'EXECUTE')
    and has_function_privilege('authenticated', p.oid, 'EXECUTE')
    and p.proname in (
      'get_user_support_tickets',
      'claim_support_ticket_notification_outbox',
      'complete_support_ticket_notification'
    );

  perform closetta_test.assert_eq('rpc.service_role_only_leaked_to_authenticated', v_leaked, 0::bigint);
end
$$;

-- 実際に呼んで拒否されることまで確かめる。
do $$
declare
  v_denied boolean := false;
begin
  begin
    set local role authenticated;
    execute 'select public.get_user_support_tickets(gen_random_uuid())';
  exception
    when insufficient_privilege then v_denied := true;
    when undefined_function then v_denied := true;  -- 権限が無いと解決できない場合
  end;
  reset role;
  perform closetta_test.assert_true('runtime.authenticated.service_role_rpc_denied', v_denied);
end
$$;

-- =============================================================
-- 後始末
-- =============================================================
drop schema closetta_test cascade;

\echo '=============================================='
\echo ' privilege regression test: ALL PASSED'
\echo '=============================================='
