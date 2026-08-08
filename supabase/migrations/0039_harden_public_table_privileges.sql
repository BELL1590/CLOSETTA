-- =============================================================
-- CLOSETTA Phase OPS-HARDEN-2 : 0039
-- public schema の Table 権限 Hardening（Correction Migration）
--
-- 背景:
--   0001〜0030 で作った legacy table は、Supabase の既定 Default Privileges
--   （`alter default privileges in schema public grant all on tables
--     to postgres, anon, authenticated, service_role`）を通じて
--   anon / authenticated に **ALL** が付いていた。
--   その中に TRUNCATE / REFERENCES / TRIGGER が含まれる。
--
--   PostgREST はこの 3 つを公開しないため即時の攻撃経路ではないが、
--   Data API Role にとって不要な権限なので除去する。
--   0031 以降の table は migration 側で明示的に
--   `revoke all ... grant select ...` しているため既に該当しない。
--
-- このファイルがやること / やらないこと:
--   やる   : anon / authenticated から TRUNCATE / REFERENCES / TRIGGER を除去
--   やる   : 同じ権限が将来の新規 Table へ再付与されないよう Default ACL を補正
--   やらない: SELECT / INSERT / UPDATE / DELETE の変更（RLS と併せた現行設計を維持）
--   やらない: service_role の権限変更
--   やらない: auth / storage / extensions schema への変更
--   やらない: 0001〜0038 の書き換え（Freeze 済み）
--
-- 冪等。複数回流しても結果は変わらない。
-- =============================================================

-- -------------------------------------------------------------
-- 1. 既存 Table から TRUNCATE / REFERENCES / TRIGGER を除去する
--
--    `on all tables in schema public` は実行時点で存在する table を
--    列挙するだけなので、0031 以降の「元から付いていない」table に対しては
--    何も起こらない（no-op）。
-- -------------------------------------------------------------
revoke truncate, references, trigger
  on all tables in schema public
  from anon, authenticated;

-- -------------------------------------------------------------
-- 2. Default Privileges を補正する
--
--    Default ACL は「その ACL を設定した Role が新しく Table を作ったとき」
--    にだけ適用される。したがって補正先を決め打ちしてはいけない。
--
--    ここでは Owner Role を推測せず、次の両方を満たす Role にだけ
--    `alter default privileges ... revoke` を発行する。
--
--      (a) 実際に public schema の Table を所有している Role
--          = 今後 migration で Table を作る Role
--      (b) pg_default_acl 上で anon / authenticated へ
--          TRUNCATE(D) / REFERENCES(x) / TRIGGER(t) を与えている Role
--
--    (a) を条件に入れることで、Supabase が管理する supabase_admin など
--    「public schema に Table を作らない Role」の Default ACL には触れない。
--
--    権限不足で ALTER できない場合は WARNING を出して継続する。
--    migration 全体を失敗させないが、黙って握りつぶしもしない。
-- -------------------------------------------------------------
do $$
declare
  v_role text;
begin
  for v_role in
    select distinct pg_get_userbyid(d.defaclrole)
    from pg_default_acl d
    join pg_namespace n on n.oid = d.defaclnamespace
    where n.nspname = 'public'
      and d.defaclobjtype = 'r'  -- r = table
      -- (b) anon / authenticated へ D / x / t のいずれかを与えている
      and exists (
        select 1
        from aclexplode(d.defaclacl) a
        where pg_get_userbyid(a.grantee) in ('anon', 'authenticated')
          and a.privilege_type in ('TRUNCATE', 'REFERENCES', 'TRIGGER')
      )
      -- (a) 実際に public schema の Table を所有している Role
      and exists (
        select 1
        from pg_class c
        join pg_namespace cn on cn.oid = c.relnamespace
        where cn.nspname = 'public'
          and c.relkind in ('r', 'p')
          and c.relowner = d.defaclrole
      )
  loop
    begin
      execute format(
        'alter default privileges for role %I in schema public '
        'revoke truncate, references, trigger on tables from anon, authenticated',
        v_role
      );
      raise notice
        '0039: default privileges hardened for role %', v_role;
    exception
      when insufficient_privilege then
        raise warning
          '0039: could not alter default privileges for role % (insufficient privilege). '
          'Future tables created by this role may regain TRUNCATE/REFERENCES/TRIGGER.',
          v_role;
    end;
  end loop;
end
$$;
