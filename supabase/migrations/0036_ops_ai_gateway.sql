-- =============================================================
-- CLOSETTA Phase OPS-6 : AI Gateway・Kill Switch・Fallback・品質/コスト監視
--
-- 監査で確認した最新番号 0035 の次として 0036 を採番した。
-- **既存 migration は書き換えない**。
--
-- 監査結果（AI を呼ぶ Edge Function）:
--   ai-outfit               → feature_key = ai_outfit
--   ai-image-tagging        → feature_key = image_tagging
--   update-trend-dictionary → feature_key = trend_dictionary_update
--   ai-provider-health      → 状態確認のみ（Feature ではない）
--
-- 方針:
--   1. **API Key は Supabase Edge Secrets が正本**。DB へ保存しない
--   2. Ops から Secret を編集できない。任意 Endpoint も持たせない
--   3. Provider 名・Model 名・内部 Error を Flutter へ出さない
--   4. Prompt / 画像 / base64 / AI 出力 / User ID / Item ID を
--      運用ログへ保存しない（**列そのものを作らない**）
--   5. disabled 判定は Credit 消費・画像送信より前
--   6. Fallback は最大 1 回（Primary と合わせて最大 2 Attempt）
--   7. 未検証 Model を active 扱いしない
--   8. 価格を推測して Seed しない
--   9. Kill Switch は AI だけを止める（アプリ全体を止めない）
--  10. Incident / Push を自動作成・自動送信しない
--
-- 冪等に書く。
-- =============================================================

-- ------------------------------------------------------------
-- 1. Permission 追加（0028 のカタログへ足す）
-- ------------------------------------------------------------
insert into public.admin_permissions (permission_key, description) values
  ('ai.health.run', 'AI Provider の疎通確認・Smoke Test（OPS-6）'),
  ('ai.cost.write', 'AI Model の価格設定の更新（OPS-6）')
on conflict (permission_key) do update
  set description = excluded.description;

insert into public.admin_role_permissions (role, permission_key) values
  ('owner', 'ai.health.run'),
  ('owner', 'ai.cost.write'),
  ('operations_admin', 'ai.health.run'),
  ('support', 'ai.read')
on conflict (role, permission_key) do nothing;

-- readonly は ai.read のみ（0028 のまま）。

-- ------------------------------------------------------------
-- 2. ai_model_catalog
--
-- **API Key / Endpoint / Service Account を持たせない。**
-- 価格は「設定されたときだけ」入る（推測して Seed しない）。
-- ------------------------------------------------------------
create table if not exists public.ai_model_catalog (
  id uuid primary key default gen_random_uuid(),
  provider_key text not null,
  model_key text not null,
  display_name text not null,
  capabilities text[] not null default '{}',
  lifecycle_status text not null default 'unverified',
  is_selectable boolean not null default false,
  max_input_tokens integer,
  max_output_tokens integer,
  -- 価格は「100 万トークンあたりのマイクロ単位」。未設定なら null。
  input_cost_micros_per_million bigint,
  output_cost_micros_per_million bigint,
  pricing_currency text,
  pricing_effective_at timestamptz,
  pricing_source text,
  verified_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  unique (provider_key, model_key),
  constraint ai_model_provider_check
    check (provider_key in ('gemini')),
  constraint ai_model_key_format
    check (model_key ~ '^[a-z0-9][a-z0-9._-]{1,63}$'),
  constraint ai_model_display_len
    check (length(display_name) between 1 and 60),
  constraint ai_model_lifecycle_check
    check (lifecycle_status in ('unverified', 'active', 'candidate',
                               'deprecated', 'blocked')),
  constraint ai_model_currency_check
    check (pricing_currency is null
           or pricing_currency in ('USD', 'JPY')),
  constraint ai_model_pricing_source_len
    check (pricing_source is null or length(pricing_source) <= 60),
  -- 価格は「値・通貨・適用日」が揃っているときだけ有効とみなす。
  constraint ai_model_pricing_complete
    check ((input_cost_micros_per_million is null
            and output_cost_micros_per_million is null
            and pricing_currency is null
            and pricing_effective_at is null)
           or (input_cost_micros_per_million is not null
               and output_cost_micros_per_million is not null
               and pricing_currency is not null
               and pricing_effective_at is not null)),
  -- 未検証・非推奨・停止中は選択できない。
  constraint ai_model_selectable_requires_active
    check (not is_selectable or lifecycle_status in ('active', 'candidate'))
);

create index if not exists ai_model_catalog_lifecycle_idx
  on public.ai_model_catalog(lifecycle_status, provider_key);

drop trigger if exists set_ai_model_catalog_updated_at
  on public.ai_model_catalog;
create trigger set_ai_model_catalog_updated_at
  before update on public.ai_model_catalog
  for each row execute function public.set_updated_at();

-- capabilities の値を検証する（allowlist 外を弾く）。
create or replace function public.ai_validate_capabilities()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_cap text;
begin
  foreach v_cap in array coalesce(new.capabilities, '{}') loop
    if v_cap not in ('text', 'image_input', 'json_schema', 'grounding') then
      raise exception 'AI_INVALID_CAPABILITY' using errcode = '22023';
    end if;
  end loop;
  return new;
end;
$$;

revoke all on function public.ai_validate_capabilities()
  from public, anon, authenticated;

drop trigger if exists validate_ai_model_capabilities
  on public.ai_model_catalog;
create trigger validate_ai_model_capabilities
  before insert or update on public.ai_model_catalog
  for each row execute function public.ai_validate_capabilities();

-- 監査で確認した「現在コードが使っている Model 文字列」だけを Seed する。
-- **利用可能性を断定せず lifecycle_status = 'unverified' で入れる。**
-- 価格は推測しない（すべて null）。
insert into public.ai_model_catalog (
  provider_key, model_key, display_name, capabilities, lifecycle_status,
  is_selectable
) values
  ('gemini', 'gemini-2.0-flash', 'Gemini 2.0 Flash',
   array['text', 'image_input', 'json_schema'], 'unverified', false),
  ('gemini', 'gemini-2.5-flash', 'Gemini 2.5 Flash',
   array['text', 'image_input', 'json_schema', 'grounding'],
   'unverified', false),
  ('gemini', 'gemini-2.5-flash-lite', 'Gemini 2.5 Flash Lite',
   array['text', 'image_input', 'json_schema'], 'unverified', false)
on conflict (provider_key, model_key) do nothing;

-- ------------------------------------------------------------
-- 3. ai_feature_routes
-- ------------------------------------------------------------
create table if not exists public.ai_feature_routes (
  feature_key text primary key,
  mode text not null default 'enabled',
  primary_provider_key text,
  primary_model_key text,
  fallback_provider_key text,
  fallback_model_key text,
  fallback_enabled boolean not null default false,
  timeout_ms integer not null default 15000,
  max_provider_attempts integer not null default 2,
  current_version integer not null default 1,
  updated_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now(),

  constraint ai_feature_key_check
    check (feature_key in ('ai_outfit', 'image_tagging',
                           'trend_dictionary_update')),
  constraint ai_route_mode_check
    check (mode in ('enabled', 'mock', 'disabled')),
  constraint ai_route_timeout_range
    check (timeout_ms between 3000 and 60000),
  constraint ai_route_attempts_range
    check (max_provider_attempts between 1 and 2),
  constraint ai_route_version_positive
    check (current_version >= 1),
  -- enabled は Primary が必須。
  constraint ai_route_enabled_requires_primary
    check (mode <> 'enabled'
           or (primary_provider_key is not null
               and primary_model_key is not null)),
  -- Primary と Fallback が同一なら拒否。
  constraint ai_route_fallback_differs
    check (not fallback_enabled
           or primary_provider_key is distinct from fallback_provider_key
           or primary_model_key is distinct from fallback_model_key),
  -- Fallback を使うなら Fallback Model が必要。
  constraint ai_route_fallback_requires_model
    check (not fallback_enabled
           or (fallback_provider_key is not null
               and fallback_model_key is not null))
);

-- mock は「安全な Mock が既に存在する Feature」だけ選べる。
-- 監査結果: ai_outfit（buildMockOutfit）/ image_tagging（モック候補）は Mock あり。
-- trend_dictionary_update は dryRun であり Mock ではないため不可。
create or replace function public.ai_feature_supports_mock(p_feature_key text)
returns boolean
language sql
immutable
set search_path = public
as $$
  select p_feature_key in ('ai_outfit', 'image_tagging');
$$;

revoke all on function public.ai_feature_supports_mock(text)
  from public, anon;
grant execute on function public.ai_feature_supports_mock(text)
  to authenticated;
grant execute on function public.ai_feature_supports_mock(text)
  to service_role;

alter table public.ai_feature_routes
  drop constraint if exists ai_route_mock_supported;
alter table public.ai_feature_routes
  add constraint ai_route_mock_supported
  check (mode <> 'mock' or public.ai_feature_supports_mock(feature_key));

drop trigger if exists set_ai_feature_routes_updated_at
  on public.ai_feature_routes;
create trigger set_ai_feature_routes_updated_at
  before update on public.ai_feature_routes
  for each row execute function public.set_updated_at();

-- 初期値。監査で確認した既存 Edge Function の既定 Model をそのまま取り込む。
-- **Fallback は既定で無効**（未検証 Model へ自動で流さない）。
-- Runtime Config が取れないとき、Edge Function は Env へ Fallback せず
-- 固定の一時停止エラーを返す（§6）。そのため mode は enabled で取り込む。
insert into public.ai_feature_routes (
  feature_key, mode, primary_provider_key, primary_model_key,
  fallback_enabled, timeout_ms, max_provider_attempts
) values
  ('ai_outfit', 'enabled', 'gemini', 'gemini-2.0-flash', false, 15000, 2),
  ('image_tagging', 'enabled', 'gemini', 'gemini-2.5-flash-lite',
   false, 15000, 2),
  ('trend_dictionary_update', 'enabled', 'gemini', 'gemini-2.5-flash',
   false, 30000, 1)
on conflict (feature_key) do nothing;

-- 既存 trend_update_runs へ blocked / skipped を追加する。
-- Kill Switch で disabled のとき、辞書を壊さず「実行しなかった」履歴を残す。
alter table public.trend_update_runs
  drop constraint if exists trend_update_runs_status_check;
alter table public.trend_update_runs
  add constraint trend_update_runs_status_check
  check (status in ('running', 'success', 'failed', 'dry_run',
                    'blocked', 'skipped'));

-- ------------------------------------------------------------
-- 4. ai_route_versions（不変履歴）
--
-- Secret / Prompt / User 情報を入れない。
-- ------------------------------------------------------------
create table if not exists public.ai_route_versions (
  id uuid primary key default gen_random_uuid(),
  feature_key text not null,
  version integer not null,
  config_snapshot jsonb not null,
  change_reason_code text not null,
  change_note text,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),

  unique (feature_key, version),
  constraint ai_route_versions_reason_check
    check (change_reason_code in ('initial_import', 'model_upgrade',
                                  'provider_incident', 'cost_control',
                                  'quality_issue', 'manual_disable',
                                  'manual_enable', 'rollback', 'maintenance')),
  constraint ai_route_versions_note_len
    check (change_note is null or length(change_note) <= 300)
);

create index if not exists ai_route_versions_feature_idx
  on public.ai_route_versions(feature_key, version desc);

-- 初期 Version を記録する。
insert into public.ai_route_versions (
  feature_key, version, config_snapshot, change_reason_code, change_note
)
select r.feature_key, r.current_version,
       jsonb_build_object(
         'mode', r.mode,
         'primaryProvider', r.primary_provider_key,
         'primaryModel', r.primary_model_key,
         'fallbackEnabled', r.fallback_enabled,
         'fallbackProvider', r.fallback_provider_key,
         'fallbackModel', r.fallback_model_key,
         'timeoutMs', r.timeout_ms,
         'maxProviderAttempts', r.max_provider_attempts),
       'initial_import',
       '既存 Edge Function の設定を取り込み'
from public.ai_feature_routes r
where not exists (
  select 1 from public.ai_route_versions v
  where v.feature_key = r.feature_key and v.version = r.current_version
);

-- ------------------------------------------------------------
-- 5. ai_provider_request_logs
--
-- **保存しない**: Request ID 平文 / User ID / Prompt / Note / Scene /
-- 画像 / base64 / URL / Item ID / AI 出力 / Email / IP / JWT / API Key。
-- request_hash は Edge 側で SHA-256 にしてから渡す。
-- ------------------------------------------------------------
create table if not exists public.ai_provider_request_logs (
  id uuid primary key default gen_random_uuid(),
  request_hash text not null,
  feature_key text not null,
  route_version integer,
  mode text not null,
  provider_key text,
  model_key text,
  attempt_no integer not null default 1,
  is_fallback boolean not null default false,
  outcome text not null,
  error_code text,
  latency_ms integer,
  input_tokens integer,
  output_tokens integer,
  estimated_cost_micros bigint,
  credit_consumed boolean not null default false,
  credit_refunded boolean not null default false,
  created_at timestamptz not null default now(),

  -- SHA-256 の hex のみ（平文の Request ID を入れさせない）。
  constraint ai_request_logs_hash_format
    check (request_hash ~ '^[0-9a-f]{64}$'),
  constraint ai_request_logs_feature_check
    check (feature_key in ('ai_outfit', 'image_tagging',
                           'trend_dictionary_update')),
  constraint ai_request_logs_mode_check
    check (mode in ('enabled', 'mock', 'disabled')),
  constraint ai_request_logs_outcome_check
    check (outcome in ('success', 'mock_success', 'disabled', 'provider_error',
                       'timeout', 'invalid_response', 'validation_error',
                       'credit_insufficient', 'internal_error',
                       'fallback_success', 'fallback_failed')),
  constraint ai_request_logs_error_format
    check (error_code is null or error_code ~ '^[a-z][a-z0-9_]{0,39}$'),
  constraint ai_request_logs_attempt_range
    check (attempt_no between 1 and 2)
);

create index if not exists ai_request_logs_created_idx
  on public.ai_provider_request_logs(created_at desc);
create index if not exists ai_request_logs_feature_idx
  on public.ai_provider_request_logs(feature_key, created_at desc);

-- ------------------------------------------------------------
-- 6. ai_health_checks
--
-- 応答本文を保存しない。
-- ------------------------------------------------------------
create table if not exists public.ai_health_checks (
  id uuid primary key default gen_random_uuid(),
  feature_key text,
  provider_key text not null,
  model_key text not null,
  check_type text not null,
  status text not null,
  reason_code text,
  latency_ms integer,
  requested_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),

  constraint ai_health_check_type_check
    check (check_type in ('metadata', 'smoke_test')),
  constraint ai_health_status_check
    check (status in ('ok', 'failed', 'skipped')),
  constraint ai_health_reason_format
    check (reason_code is null or reason_code ~ '^[a-z][a-z0-9_]{0,39}$')
);

create index if not exists ai_health_checks_model_idx
  on public.ai_health_checks(provider_key, model_key, created_at desc);

-- ------------------------------------------------------------
-- 7. ai_daily_usage_aggregates
-- ------------------------------------------------------------
create table if not exists public.ai_daily_usage_aggregates (
  id uuid primary key default gen_random_uuid(),
  usage_date date not null,
  feature_key text not null,
  provider_key text,
  model_key text,
  request_count integer not null default 0,
  success_count integer not null default 0,
  fallback_count integer not null default 0,
  error_count integer not null default 0,
  input_tokens bigint not null default 0,
  output_tokens bigint not null default 0,
  estimated_cost_micros bigint,
  p50_latency_ms integer,
  p95_latency_ms integer,
  created_at timestamptz not null default now(),

  unique (usage_date, feature_key, provider_key, model_key)
);

create index if not exists ai_daily_usage_date_idx
  on public.ai_daily_usage_aggregates(usage_date desc);

-- ------------------------------------------------------------
-- 8. RLS
--
-- SELECT だけポリシーを作る。INSERT / UPDATE / DELETE は作らない。
-- ------------------------------------------------------------
alter table public.ai_model_catalog enable row level security;
alter table public.ai_feature_routes enable row level security;
alter table public.ai_route_versions enable row level security;
alter table public.ai_provider_request_logs enable row level security;
alter table public.ai_health_checks enable row level security;
alter table public.ai_daily_usage_aggregates enable row level security;

drop policy if exists "ai_model_catalog_select_ops" on public.ai_model_catalog;
create policy "ai_model_catalog_select_ops" on public.ai_model_catalog
  for select using (public.has_admin_permission('ai.read'));

drop policy if exists "ai_feature_routes_select_ops" on public.ai_feature_routes;
create policy "ai_feature_routes_select_ops" on public.ai_feature_routes
  for select using (public.has_admin_permission('ai.read'));

drop policy if exists "ai_route_versions_select_ops" on public.ai_route_versions;
create policy "ai_route_versions_select_ops" on public.ai_route_versions
  for select using (public.has_admin_permission('ai.read'));

drop policy if exists "ai_health_checks_select_ops" on public.ai_health_checks;
create policy "ai_health_checks_select_ops" on public.ai_health_checks
  for select using (public.has_admin_permission('ai.read'));

drop policy if exists "ai_daily_usage_select_ops"
  on public.ai_daily_usage_aggregates;
create policy "ai_daily_usage_select_ops" on public.ai_daily_usage_aggregates
  for select using (public.has_admin_permission('ai.read'));

-- 生の request logs はブラウザから読ませない（集計 RPC 経由のみ）。

revoke all on table public.ai_model_catalog from public, anon, authenticated;
revoke all on table public.ai_feature_routes from public, anon, authenticated;
revoke all on table public.ai_route_versions from public, anon, authenticated;
revoke all on table public.ai_provider_request_logs
  from public, anon, authenticated;
revoke all on table public.ai_health_checks from public, anon, authenticated;
revoke all on table public.ai_daily_usage_aggregates
  from public, anon, authenticated;

grant select on table public.ai_model_catalog to authenticated;
grant select on table public.ai_feature_routes to authenticated;
grant select on table public.ai_route_versions to authenticated;
grant select on table public.ai_health_checks to authenticated;
grant select on table public.ai_daily_usage_aggregates to authenticated;

grant select, insert, update on table public.ai_model_catalog to service_role;
grant select, insert, update on table public.ai_feature_routes to service_role;
grant select, insert on table public.ai_route_versions to service_role;
grant select, insert, delete on table public.ai_provider_request_logs
  to service_role;
grant select, insert, delete on table public.ai_health_checks to service_role;
grant select, insert, update, delete on table public.ai_daily_usage_aggregates
  to service_role;

-- ------------------------------------------------------------
-- 9. 共通ヘルパー
-- ------------------------------------------------------------
create or replace function public.ai_require(p_permission_key text)
returns void
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.has_admin_permission(p_permission_key) then
    raise exception 'ai permission denied' using errcode = '42501';
  end if;
end;
$$;

revoke all on function public.ai_require(text)
  from public, anon, authenticated;
grant execute on function public.ai_require(text) to service_role;

-- Route を取得して Optimistic Lock を確認する。
create or replace function public.ai_route_fetch_locked(
  p_feature_key text,
  p_expected_version integer
) returns public.ai_feature_routes
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.ai_feature_routes%rowtype;
begin
  select * into v_row from public.ai_feature_routes
  where feature_key = p_feature_key for update;
  if not found then
    raise exception 'OPS_AI_FEATURE_NOT_FOUND' using errcode = 'P0002';
  end if;
  if p_expected_version is null
     or v_row.current_version is distinct from p_expected_version then
    raise exception 'OPS_AI_VERSION_CONFLICT' using errcode = '40001';
  end if;
  return v_row;
end;
$$;

revoke all on function public.ai_route_fetch_locked(text, integer)
  from public, anon, authenticated;
grant execute on function public.ai_route_fetch_locked(text, integer)
  to service_role;

-- Model が公開（enabled）に使えるかを確認する。
-- **未検証 Model を enabled にしない。直近の Health 成功が必要。**
create or replace function public.ai_model_publishable(
  p_provider_key text,
  p_model_key text
) returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.ai_model_catalog m
    where m.provider_key = p_provider_key
      and m.model_key = p_model_key
      and m.lifecycle_status in ('active', 'candidate')
      and m.is_selectable
      and m.verified_at is not null
  );
$$;

revoke all on function public.ai_model_publishable(text, text)
  from public, anon;
grant execute on function public.ai_model_publishable(text, text)
  to authenticated;
grant execute on function public.ai_model_publishable(text, text)
  to service_role;

-- Model が指定の capability を持つか。
create or replace function public.ai_model_has_capability(
  p_provider_key text,
  p_model_key text,
  p_capability text
) returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.ai_model_catalog m
    where m.provider_key = p_provider_key
      and m.model_key = p_model_key
      and p_capability = any(m.capabilities)
  );
$$;

revoke all on function public.ai_model_has_capability(text, text, text)
  from public, anon;
grant execute on function public.ai_model_has_capability(text, text, text)
  to authenticated;
grant execute on function public.ai_model_has_capability(text, text, text)
  to service_role;

-- Route の内容を検証する（公開前チェック）。
-- 問題があれば理由コードの配列を返す（空なら OK）。
create or replace function public.ai_validate_route(
  p_feature_key text,
  p_mode text,
  p_primary_provider text,
  p_primary_model text,
  p_fallback_enabled boolean,
  p_fallback_provider text,
  p_fallback_model text
) returns text[]
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_issues text[] := '{}';
begin
  if p_mode not in ('enabled', 'mock', 'disabled') then
    v_issues := array_append(v_issues, 'invalid_mode');
  end if;

  if p_mode = 'mock' and not public.ai_feature_supports_mock(p_feature_key) then
    v_issues := array_append(v_issues, 'mock_not_supported');
  end if;

  if p_mode = 'enabled' then
    if p_primary_provider is null or p_primary_model is null then
      v_issues := array_append(v_issues, 'primary_required');
    elsif not public.ai_model_publishable(p_primary_provider, p_primary_model) then
      -- 未検証 / deprecated / blocked / Health 未成功。
      v_issues := array_append(v_issues, 'primary_not_publishable');
    end if;

    -- 画像タグ付けの Model は image_input が必須。
    if p_feature_key = 'image_tagging'
       and p_primary_provider is not null and p_primary_model is not null
       and not public.ai_model_has_capability(
             p_primary_provider, p_primary_model, 'image_input') then
      v_issues := array_append(v_issues, 'primary_missing_image_input');
    end if;
  end if;

  if coalesce(p_fallback_enabled, false) then
    if p_fallback_provider is null or p_fallback_model is null then
      v_issues := array_append(v_issues, 'fallback_required');
    else
      if p_fallback_provider = p_primary_provider
         and p_fallback_model = p_primary_model then
        v_issues := array_append(v_issues, 'fallback_same_as_primary');
      end if;
      if not public.ai_model_publishable(p_fallback_provider, p_fallback_model) then
        v_issues := array_append(v_issues, 'fallback_not_publishable');
      end if;
      if p_feature_key = 'image_tagging'
         and not public.ai_model_has_capability(
               p_fallback_provider, p_fallback_model, 'image_input') then
        v_issues := array_append(v_issues, 'fallback_missing_image_input');
      end if;
    end if;
  end if;

  return v_issues;
end;
$$;

revoke all on function public.ai_validate_route(
  text, text, text, text, boolean, text, text) from public, anon;
grant execute on function public.ai_validate_route(
  text, text, text, text, boolean, text, text) to authenticated;
grant execute on function public.ai_validate_route(
  text, text, text, text, boolean, text, text) to service_role;

-- Route Version を記録する（不変・追記のみ）。
create or replace function public.ai_record_route_version(
  p_feature_key text,
  p_version integer,
  p_reason_code text,
  p_note text
) returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.ai_feature_routes%rowtype;
begin
  select * into v_row from public.ai_feature_routes
  where feature_key = p_feature_key;

  insert into public.ai_route_versions (
    feature_key, version, config_snapshot, change_reason_code, change_note,
    created_by
  ) values (
    p_feature_key, p_version,
    jsonb_build_object(
      'mode', v_row.mode,
      'primaryProvider', v_row.primary_provider_key,
      'primaryModel', v_row.primary_model_key,
      'fallbackEnabled', v_row.fallback_enabled,
      'fallbackProvider', v_row.fallback_provider_key,
      'fallbackModel', v_row.fallback_model_key,
      'timeoutMs', v_row.timeout_ms,
      'maxProviderAttempts', v_row.max_provider_attempts),
    p_reason_code, left(p_note, 300), auth.uid()
  )
  on conflict (feature_key, version) do nothing;
end;
$$;

revoke all on function public.ai_record_route_version(
  text, integer, text, text) from public, anon, authenticated;
grant execute on function public.ai_record_route_version(
  text, integer, text, text) to service_role;

-- ------------------------------------------------------------
-- 10. Runtime Config（service_role のみ）
--
-- **Secret / Pricing / Admin ID / Change Note / Prompt / Endpoint を
-- 返さない。**
-- ------------------------------------------------------------
create or replace function public.get_ai_runtime_config(p_feature_key text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_row public.ai_feature_routes%rowtype;
  v_primary_caps text[];
  v_fallback_caps text[];
begin
  select * into v_row from public.ai_feature_routes
  where feature_key = p_feature_key;
  if not found then
    raise exception 'OPS_AI_FEATURE_NOT_FOUND' using errcode = 'P0002';
  end if;

  -- Capability は Edge 側の実行時ガード（image_input 必須など）に使う。
  -- Secret / Pricing / Endpoint ではないので返してよい。
  select m.capabilities into v_primary_caps
  from public.ai_model_catalog m
  where m.provider_key = v_row.primary_provider_key
    and m.model_key = v_row.primary_model_key;

  select m.capabilities into v_fallback_caps
  from public.ai_model_catalog m
  where m.provider_key = v_row.fallback_provider_key
    and m.model_key = v_row.fallback_model_key;

  return jsonb_build_object(
    'featureKey', v_row.feature_key,
    'mode', v_row.mode,
    'primary', case
      when v_row.primary_model_key is null then null
      else jsonb_build_object('provider', v_row.primary_provider_key,
                              'model', v_row.primary_model_key,
                              'capabilities',
                              to_jsonb(coalesce(v_primary_caps, '{}'))) end,
    'fallback', jsonb_build_object(
      'enabled', v_row.fallback_enabled,
      'provider', v_row.fallback_provider_key,
      'model', v_row.fallback_model_key,
      'capabilities', to_jsonb(coalesce(v_fallback_caps, '{}'))),
    'timeoutMs', v_row.timeout_ms,
    'maxProviderAttempts', v_row.max_provider_attempts,
    'routeVersion', v_row.current_version
  );
end;
$$;

revoke all on function public.get_ai_runtime_config(text)
  from public, anon, authenticated;
grant execute on function public.get_ai_runtime_config(text) to service_role;

-- ------------------------------------------------------------
-- 11. Request Log の記録（service_role のみ）
--
-- Prompt / 画像 / AI 出力 / User ID / Item ID は引数に無い。
-- ------------------------------------------------------------
create or replace function public.record_ai_request_log(
  p_request_hash text,
  p_feature_key text,
  p_route_version integer,
  p_mode text,
  p_provider_key text,
  p_model_key text,
  p_attempt_no integer,
  p_is_fallback boolean,
  p_outcome text,
  p_error_code text,
  p_latency_ms integer,
  p_input_tokens integer,
  p_output_tokens integer,
  p_credit_consumed boolean,
  p_credit_refunded boolean
) returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_model public.ai_model_catalog%rowtype;
  v_cost bigint := null;
begin
  if p_request_hash !~ '^[0-9a-f]{64}$' then
    raise exception 'AI_INVALID_REQUEST_HASH' using errcode = '22023';
  end if;

  -- 推定コストは「価格・通貨・適用日・Token 数」がすべて揃うときだけ計算する。
  if p_provider_key is not null and p_model_key is not null then
    select * into v_model from public.ai_model_catalog
    where provider_key = p_provider_key and model_key = p_model_key;

    if found
       and v_model.input_cost_micros_per_million is not null
       and v_model.output_cost_micros_per_million is not null
       and v_model.pricing_currency is not null
       and v_model.pricing_effective_at is not null
       and v_model.pricing_effective_at <= now()
       and p_input_tokens is not null
       and p_output_tokens is not null then
      v_cost := (v_model.input_cost_micros_per_million::numeric
                   * p_input_tokens / 1000000
                 + v_model.output_cost_micros_per_million::numeric
                   * p_output_tokens / 1000000)::bigint;
    end if;
  end if;

  insert into public.ai_provider_request_logs (
    request_hash, feature_key, route_version, mode, provider_key, model_key,
    attempt_no, is_fallback, outcome, error_code, latency_ms,
    input_tokens, output_tokens, estimated_cost_micros,
    credit_consumed, credit_refunded
  ) values (
    p_request_hash, p_feature_key, p_route_version, p_mode,
    p_provider_key, p_model_key, coalesce(p_attempt_no, 1),
    coalesce(p_is_fallback, false), p_outcome, p_error_code, p_latency_ms,
    p_input_tokens, p_output_tokens, v_cost,
    coalesce(p_credit_consumed, false), coalesce(p_credit_refunded, false)
  );
end;
$$;

revoke all on function public.record_ai_request_log(
  text, text, integer, text, text, text, integer, boolean, text, text,
  integer, integer, integer, boolean, boolean)
  from public, anon, authenticated;
grant execute on function public.record_ai_request_log(
  text, text, integer, text, text, text, integer, boolean, text, text,
  integer, integer, integer, boolean, boolean) to service_role;

-- Health 結果の記録（応答本文は受け取らない）。
create or replace function public.record_ai_health_check(
  p_feature_key text,
  p_provider_key text,
  p_model_key text,
  p_check_type text,
  p_status text,
  p_reason_code text,
  p_latency_ms integer
) returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.ai_health_checks (
    feature_key, provider_key, model_key, check_type, status, reason_code,
    latency_ms, requested_by
  ) values (
    p_feature_key, p_provider_key, p_model_key, p_check_type, p_status,
    p_reason_code, p_latency_ms, auth.uid()
  );

  -- 成功したら verified_at を更新する（active 化は別操作）。
  if p_status = 'ok' then
    update public.ai_model_catalog
    set verified_at = now()
    where provider_key = p_provider_key and model_key = p_model_key;
  end if;
end;
$$;

revoke all on function public.record_ai_health_check(
  text, text, text, text, text, text, integer)
  from public, anon, authenticated;
grant execute on function public.record_ai_health_check(
  text, text, text, text, text, text, integer) to service_role;

-- Smoke Test の Rate Limit（1 Model 5 分に 1 回 / 管理者 1 時間 30 回）。
create or replace function public.check_ai_smoke_rate_limit(
  p_provider_key text,
  p_model_key text
) returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_count integer;
begin
  select count(*)::integer into v_count
  from public.ai_health_checks
  where check_type = 'smoke_test'
    and provider_key = p_provider_key
    and model_key = p_model_key
    and created_at > now() - interval '5 minutes';
  if v_count > 0 then
    return false;
  end if;

  select count(*)::integer into v_count
  from public.ai_health_checks
  where check_type = 'smoke_test'
    and requested_by = auth.uid()
    and created_at > now() - interval '1 hour';
  return v_count < 30;
end;
$$;

revoke all on function public.check_ai_smoke_rate_limit(text, text)
  from public, anon, authenticated;
grant execute on function public.check_ai_smoke_rate_limit(text, text)
  to service_role;

-- ------------------------------------------------------------
-- 11.5 Provider Health（呼び出し元 JWT で実行する 2 段構え）
--
-- ai-provider-health Edge Function は Body で任意 Model / 任意 Endpoint /
-- 任意 Prompt / API Key を受け取らない。**Model は必ず DB から解決する。**
--   metadata   : ai.read または ai.health.run
--   smoke_test : ai.health.run
-- どちらも AAL2 必須（has_admin_permission が判定する）。
-- ------------------------------------------------------------
create or replace function public.begin_ops_ai_health_check(
  p_feature_key text,
  p_check_type text
) returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_route public.ai_feature_routes%rowtype;
  v_model public.ai_model_catalog%rowtype;
begin
  if p_check_type not in ('metadata', 'smoke_test') then
    raise exception 'OPS_AI_INVALID_CHECK_TYPE' using errcode = '22023';
  end if;

  if p_check_type = 'smoke_test' then
    if not public.has_admin_permission('ai.health.run') then
      raise exception 'OPS_FORBIDDEN' using errcode = '42501';
    end if;
  else
    if not (public.has_admin_permission('ai.read')
            or public.has_admin_permission('ai.health.run')) then
      raise exception 'OPS_FORBIDDEN' using errcode = '42501';
    end if;
  end if;

  select * into v_route from public.ai_feature_routes
  where feature_key = p_feature_key;
  if not found then
    raise exception 'OPS_AI_FEATURE_NOT_FOUND' using errcode = 'P0002';
  end if;
  if v_route.primary_model_key is null then
    raise exception 'OPS_AI_MODEL_NOT_CONFIGURED' using errcode = 'P0002';
  end if;

  select * into v_model from public.ai_model_catalog
  where provider_key = v_route.primary_provider_key
    and model_key = v_route.primary_model_key;
  if not found then
    raise exception 'OPS_AI_MODEL_NOT_FOUND' using errcode = 'P0002';
  end if;

  if p_check_type = 'smoke_test'
     and not public.check_ai_smoke_rate_limit(
           v_model.provider_key, v_model.model_key) then
    raise exception 'OPS_AI_SMOKE_RATE_LIMITED' using errcode = 'P0001';
  end if;

  return jsonb_build_object(
    'featureKey', v_route.feature_key,
    'mode', v_route.mode,
    'provider', v_model.provider_key,
    'model', v_model.model_key,
    'capabilities', to_jsonb(v_model.capabilities),
    'lifecycleStatus', v_model.lifecycle_status,
    'routeVersion', v_route.current_version
  );
end;
$$;

revoke all on function public.begin_ops_ai_health_check(text, text)
  from public, anon;
grant execute on function public.begin_ops_ai_health_check(text, text)
  to authenticated;

-- 結果を記録する。**応答本文は受け取らない**（status / reason_code / latency のみ）。
create or replace function public.finish_ops_ai_health_check(
  p_feature_key text,
  p_provider_key text,
  p_model_key text,
  p_check_type text,
  p_status text,
  p_reason_code text,
  p_latency_ms integer
) returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if p_check_type not in ('metadata', 'smoke_test') then
    raise exception 'OPS_AI_INVALID_CHECK_TYPE' using errcode = '22023';
  end if;

  if p_check_type = 'smoke_test' then
    if not public.has_admin_permission('ai.health.run') then
      raise exception 'OPS_FORBIDDEN' using errcode = '42501';
    end if;
  else
    if not (public.has_admin_permission('ai.read')
            or public.has_admin_permission('ai.health.run')) then
      raise exception 'OPS_FORBIDDEN' using errcode = '42501';
    end if;
  end if;

  insert into public.ai_health_checks (
    feature_key, provider_key, model_key, check_type, status, reason_code,
    latency_ms, requested_by
  ) values (
    p_feature_key, p_provider_key, p_model_key, p_check_type, p_status,
    p_reason_code, p_latency_ms, auth.uid()
  );

  -- 成功したら verified_at を更新する（active 化は別操作）。
  if p_status = 'ok' then
    update public.ai_model_catalog
    set verified_at = now()
    where provider_key = p_provider_key and model_key = p_model_key;
  end if;

  perform public.log_admin_audit(
    case when p_check_type = 'smoke_test'
      then 'ai.health_smoke_test_run'
      else 'ai.health_metadata_run' end,
    case when p_status = 'ok' then 'success' else 'failure' end,
    'ai_model', p_provider_key || '/' || p_model_key, null,
    null,
    jsonb_build_object(
      'featureKey', p_feature_key,
      'checkType', p_check_type,
      'status', p_status,
      'reasonCode', p_reason_code,
      'latencyMs', p_latency_ms)
  );
end;
$$;

revoke all on function public.finish_ops_ai_health_check(
  text, text, text, text, text, text, integer) from public, anon;
grant execute on function public.finish_ops_ai_health_check(
  text, text, text, text, text, text, integer) to authenticated;

-- ------------------------------------------------------------
-- 12. Ops 参照 RPC
-- ------------------------------------------------------------
create or replace function public.get_ops_ai_overview()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case when public.has_admin_permission('ai.read') then
    jsonb_build_object(
      'features', coalesce((
        select jsonb_agg(row_to_json(t) order by t."featureKey")
        from (
          select r.feature_key as "featureKey",
                 r.mode,
                 r.primary_provider_key as "primaryProvider",
                 r.primary_model_key as "primaryModel",
                 r.fallback_enabled as "fallbackEnabled",
                 r.fallback_provider_key as "fallbackProvider",
                 r.fallback_model_key as "fallbackModel",
                 r.timeout_ms as "timeoutMs",
                 r.max_provider_attempts as "maxProviderAttempts",
                 r.current_version as "version",
                 public.ai_feature_supports_mock(r.feature_key) as "supportsMock",
                 (select count(*)::integer
                  from public.ai_provider_request_logs l
                  where l.feature_key = r.feature_key
                    and l.created_at > now() - interval '24 hours')
                   as "requestCount24h",
                 (select count(*)::integer
                  from public.ai_provider_request_logs l
                  where l.feature_key = r.feature_key
                    and l.created_at > now() - interval '24 hours'
                    and l.outcome in ('success', 'mock_success',
                                      'fallback_success'))
                   as "successCount24h",
                 (select count(*)::integer
                  from public.ai_provider_request_logs l
                  where l.feature_key = r.feature_key
                    and l.created_at > now() - interval '24 hours'
                    and l.is_fallback)
                   as "fallbackCount24h",
                 (select count(*)::integer
                  from public.ai_provider_request_logs l
                  where l.feature_key = r.feature_key
                    and l.created_at > now() - interval '24 hours'
                    and l.outcome in ('provider_error', 'timeout',
                                      'invalid_response', 'internal_error',
                                      'fallback_failed'))
                   as "errorCount24h",
                 (select percentile_disc(0.5) within group (order by l.latency_ms)
                  from public.ai_provider_request_logs l
                  where l.feature_key = r.feature_key
                    and l.latency_ms is not null
                    and l.created_at > now() - interval '24 hours')
                   as "p50LatencyMs",
                 (select percentile_disc(0.95) within group (order by l.latency_ms)
                  from public.ai_provider_request_logs l
                  where l.feature_key = r.feature_key
                    and l.latency_ms is not null
                    and l.created_at > now() - interval '24 hours')
                   as "p95LatencyMs",
                 (select coalesce(sum(l.input_tokens), 0)::bigint
                  from public.ai_provider_request_logs l
                  where l.feature_key = r.feature_key
                    and l.created_at > now() - interval '24 hours')
                   as "inputTokens24h",
                 (select coalesce(sum(l.output_tokens), 0)::bigint
                  from public.ai_provider_request_logs l
                  where l.feature_key = r.feature_key
                    and l.created_at > now() - interval '24 hours')
                   as "outputTokens24h",
                 -- 価格未設定のときは null（0 と混同させない）。
                 (select sum(l.estimated_cost_micros)
                  from public.ai_provider_request_logs l
                  where l.feature_key = r.feature_key
                    and l.estimated_cost_micros is not null
                    and l.created_at > now() - interval '24 hours')
                   as "estimatedCostMicros24h"
          from public.ai_feature_routes r
        ) t
      ), '[]'::jsonb),
      'disabledFeatureCount', (
        select count(*)::integer from public.ai_feature_routes
        where mode = 'disabled'),
      'latestHealth', coalesce((
        select jsonb_agg(row_to_json(h) order by h."createdAt" desc)
        from (
          select c.provider_key as "providerKey",
                 c.model_key as "modelKey",
                 c.check_type as "checkType",
                 c.status,
                 c.reason_code as "reasonCode",
                 c.latency_ms as "latencyMs",
                 to_char(c.created_at at time zone 'utc',
                         'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "createdAt"
          from public.ai_health_checks c
          order by c.created_at desc
          limit 10
        ) h
      ), '[]'::jsonb),
      'generatedAt', to_char(now() at time zone 'utc',
                             'YYYY-MM-DD"T"HH24:MI:SS"Z"')
    )
  else null end;
$$;

revoke all on function public.get_ops_ai_overview() from public, anon;
grant execute on function public.get_ops_ai_overview() to authenticated;
grant execute on function public.get_ops_ai_overview() to service_role;

create or replace function public.get_ops_ai_feature(p_feature_key text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_row public.ai_feature_routes%rowtype;
begin
  perform public.ai_require('ai.read');

  select * into v_row from public.ai_feature_routes
  where feature_key = p_feature_key;
  if not found then
    raise exception 'OPS_AI_FEATURE_NOT_FOUND' using errcode = 'P0002';
  end if;

  return jsonb_build_object(
    'featureKey', v_row.feature_key,
    'mode', v_row.mode,
    'primaryProvider', v_row.primary_provider_key,
    'primaryModel', v_row.primary_model_key,
    'fallbackEnabled', v_row.fallback_enabled,
    'fallbackProvider', v_row.fallback_provider_key,
    'fallbackModel', v_row.fallback_model_key,
    'timeoutMs', v_row.timeout_ms,
    'maxProviderAttempts', v_row.max_provider_attempts,
    'version', v_row.current_version,
    'supportsMock', public.ai_feature_supports_mock(v_row.feature_key),
    -- Credit 仕様は既存製品仕様のまま（OPS-6 では変えない）。
    'consumesCredit', v_row.feature_key = 'ai_outfit',
    'updatedAt', to_char(v_row.updated_at at time zone 'utc',
                         'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    -- LIMIT は派生テーブル側に置く（集計後の LIMIT は効かないため）。
    'versions', coalesce((
      select jsonb_agg(jsonb_build_object(
        'version', v.version,
        'reasonCode', v.change_reason_code,
        'config', v.config_snapshot,
        'createdAt', to_char(v.created_at at time zone 'utc',
                             'YYYY-MM-DD"T"HH24:MI:SS"Z"')
      ) order by v.version desc)
      from (
        select * from public.ai_route_versions
        where feature_key = p_feature_key
        order by version desc
        limit 20
      ) v
    ), '[]'::jsonb),
    'health', coalesce((
      select jsonb_agg(jsonb_build_object(
        'providerKey', c.provider_key,
        'modelKey', c.model_key,
        'checkType', c.check_type,
        'status', c.status,
        'reasonCode', c.reason_code,
        'latencyMs', c.latency_ms,
        'createdAt', to_char(c.created_at at time zone 'utc',
                             'YYYY-MM-DD"T"HH24:MI:SS"Z"')
      ) order by c.created_at desc)
      from (
        select * from public.ai_health_checks
        where feature_key = p_feature_key
        order by created_at desc
        limit 20
      ) c
    ), '[]'::jsonb)
  );
end;
$$;

revoke all on function public.get_ops_ai_feature(text) from public, anon;
grant execute on function public.get_ops_ai_feature(text) to authenticated;
grant execute on function public.get_ops_ai_feature(text) to service_role;

create or replace function public.get_ops_ai_models()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case when public.has_admin_permission('ai.read') then
    coalesce(jsonb_agg(row_to_json(t) order by t."providerKey", t."modelKey"),
             '[]'::jsonb)
  else null end
  from (
    select m.id,
           m.provider_key as "providerKey",
           m.model_key as "modelKey",
           m.display_name as "displayName",
           to_jsonb(m.capabilities) as capabilities,
           m.lifecycle_status as "lifecycleStatus",
           m.is_selectable as "isSelectable",
           m.max_input_tokens as "maxInputTokens",
           m.max_output_tokens as "maxOutputTokens",
           -- 価格の実値は返さず「設定済みか」だけを返す。
           (m.input_cost_micros_per_million is not null
            and m.pricing_currency is not null
            and m.pricing_effective_at is not null) as "pricingConfigured",
           m.pricing_currency as "pricingCurrency",
           to_char(m.pricing_effective_at at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "pricingEffectiveAt",
           to_char(m.verified_at at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "verifiedAt",
           (select c.status from public.ai_health_checks c
            where c.provider_key = m.provider_key
              and c.model_key = m.model_key
            order by c.created_at desc limit 1) as "lastHealthStatus",
           (select to_char(c.created_at at time zone 'utc',
                           'YYYY-MM-DD"T"HH24:MI:SS"Z"')
            from public.ai_health_checks c
            where c.provider_key = m.provider_key
              and c.model_key = m.model_key
            order by c.created_at desc limit 1) as "lastHealthAt"
    from public.ai_model_catalog m
  ) t;
$$;

revoke all on function public.get_ops_ai_models() from public, anon;
grant execute on function public.get_ops_ai_models() to authenticated;
grant execute on function public.get_ops_ai_models() to service_role;

create or replace function public.get_ops_ai_health_history(p_limit integer)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case when public.has_admin_permission('ai.read') then
    coalesce(jsonb_agg(row_to_json(t) order by t."createdAt" desc), '[]'::jsonb)
  else null end
  from (
    select c.feature_key as "featureKey",
           c.provider_key as "providerKey",
           c.model_key as "modelKey",
           c.check_type as "checkType",
           c.status,
           c.reason_code as "reasonCode",
           c.latency_ms as "latencyMs",
           to_char(c.created_at at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "createdAt"
    from public.ai_health_checks c
    order by c.created_at desc
    limit greatest(1, least(coalesce(p_limit, 50), 200))
  ) t;
$$;

revoke all on function public.get_ops_ai_health_history(integer)
  from public, anon;
grant execute on function public.get_ops_ai_health_history(integer)
  to authenticated;
grant execute on function public.get_ops_ai_health_history(integer)
  to service_role;

create or replace function public.get_ops_ai_route_history(p_limit integer)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case when public.has_admin_permission('ai.read') then
    coalesce(jsonb_agg(row_to_json(t) order by t."createdAt" desc), '[]'::jsonb)
  else null end
  from (
    select v.feature_key as "featureKey",
           v.version,
           v.config_snapshot as config,
           v.change_reason_code as "reasonCode",
           v.change_note as "note",
           to_char(v.created_at at time zone 'utc',
                   'YYYY-MM-DD"T"HH24:MI:SS"Z"') as "createdAt"
    from public.ai_route_versions v
    order by v.created_at desc
    limit greatest(1, least(coalesce(p_limit, 50), 200))
  ) t;
$$;

revoke all on function public.get_ops_ai_route_history(integer)
  from public, anon;
grant execute on function public.get_ops_ai_route_history(integer)
  to authenticated;
grant execute on function public.get_ops_ai_route_history(integer)
  to service_role;

-- ------------------------------------------------------------
-- 13. Kill Switch
-- ------------------------------------------------------------
create or replace function public.disable_ops_ai_feature(
  p_feature_key text,
  p_expected_version integer,
  p_reason_code text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.ai_feature_routes%rowtype;
  v_version integer;
begin
  perform public.ai_require('ai.route.write');

  if p_reason_code not in ('provider_incident', 'cost_control', 'quality_issue',
                           'security_review', 'maintenance',
                           'manual_emergency') then
    raise exception 'OPS_AI_INVALID_INPUT' using errcode = '22023';
  end if;

  v_row := public.ai_route_fetch_locked(p_feature_key, p_expected_version);

  update public.ai_feature_routes
  set mode = 'disabled',
      current_version = current_version + 1,
      updated_by = auth.uid()
  where feature_key = p_feature_key
  returning current_version into v_version;

  perform public.ai_record_route_version(
    p_feature_key, v_version, 'manual_disable', p_reason_code);

  perform public.log_admin_audit(
    'ai.feature_disabled', 'success', 'ai_feature_routes', p_feature_key,
    null,
    jsonb_build_object('mode', v_row.mode),
    jsonb_build_object('mode', 'disabled', 'reasonCode', p_reason_code,
                       'version', v_version),
    null, null);

  return jsonb_build_object('mode', 'disabled', 'version', v_version);
end;
$$;

revoke all on function public.disable_ops_ai_feature(text, integer, text)
  from public, anon;
grant execute on function public.disable_ops_ai_feature(text, integer, text)
  to authenticated;
grant execute on function public.disable_ops_ai_feature(text, integer, text)
  to service_role;

create or replace function public.enable_ops_ai_feature(
  p_feature_key text,
  p_expected_version integer,
  p_target_mode text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.ai_feature_routes%rowtype;
  v_version integer;
  v_issues text[];
begin
  perform public.ai_require('ai.route.write');

  if p_target_mode not in ('enabled', 'mock') then
    raise exception 'OPS_AI_INVALID_INPUT' using errcode = '22023';
  end if;

  v_row := public.ai_route_fetch_locked(p_feature_key, p_expected_version);

  -- enabled にするには Model が公開可能である必要がある。
  v_issues := public.ai_validate_route(
    p_feature_key, p_target_mode,
    v_row.primary_provider_key, v_row.primary_model_key,
    v_row.fallback_enabled,
    v_row.fallback_provider_key, v_row.fallback_model_key);
  if array_length(v_issues, 1) > 0 then
    raise exception 'OPS_AI_ROUTE_INVALID' using errcode = '22023';
  end if;

  update public.ai_feature_routes
  set mode = p_target_mode,
      current_version = current_version + 1,
      updated_by = auth.uid()
  where feature_key = p_feature_key
  returning current_version into v_version;

  perform public.ai_record_route_version(
    p_feature_key, v_version, 'manual_enable', null);

  perform public.log_admin_audit(
    'ai.feature_enabled', 'success', 'ai_feature_routes', p_feature_key,
    null,
    jsonb_build_object('mode', v_row.mode),
    jsonb_build_object('mode', p_target_mode, 'version', v_version),
    null, null);

  return jsonb_build_object('mode', p_target_mode, 'version', v_version);
end;
$$;

revoke all on function public.enable_ops_ai_feature(text, integer, text)
  from public, anon;
grant execute on function public.enable_ops_ai_feature(text, integer, text)
  to authenticated;
grant execute on function public.enable_ops_ai_feature(text, integer, text)
  to service_role;

-- 全 Feature の停止は owner のみ。**AI 以外の機能は止めない。**
-- p_expected_versions: {"ai_outfit": 3, "image_tagging": 1, ...}
-- 渡された Feature については Optimistic Lock を検証する。
create or replace function public.disable_all_ops_ai_features(
  p_expected_versions jsonb,
  p_reason_code text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role text;
  v_count integer := 0;
  v_row record;
  v_version integer;
  v_expected integer;
begin
  perform public.ai_require('ai.route.write');

  select role into v_role from public.admin_users where user_id = auth.uid();
  if v_role is distinct from 'owner' then
    raise exception 'OPS_AI_FORBIDDEN' using errcode = '42501';
  end if;

  if p_reason_code not in ('provider_incident', 'cost_control', 'quality_issue',
                           'security_review', 'maintenance',
                           'manual_emergency') then
    raise exception 'OPS_AI_INVALID_INPUT' using errcode = '22023';
  end if;

  for v_row in
    select * from public.ai_feature_routes where mode <> 'disabled' for update
  loop
    if p_expected_versions is not null
       and p_expected_versions ? v_row.feature_key then
      v_expected := (p_expected_versions ->> v_row.feature_key)::integer;
      if v_expected is distinct from v_row.current_version then
        raise exception 'OPS_AI_VERSION_CONFLICT' using errcode = '40001';
      end if;
    end if;

    update public.ai_feature_routes
    set mode = 'disabled',
        current_version = current_version + 1,
        updated_by = auth.uid()
    where feature_key = v_row.feature_key
    returning current_version into v_version;

    perform public.ai_record_route_version(
      v_row.feature_key, v_version, 'manual_disable', p_reason_code);
    v_count := v_count + 1;
  end loop;

  perform public.log_admin_audit(
    'ai.all_features_disabled', 'success', 'ai_feature_routes', 'all',
    null, null,
    jsonb_build_object('reasonCode', p_reason_code, 'count', v_count),
    null, null);

  return jsonb_build_object('disabledCount', v_count);
end;
$$;

revoke all on function public.disable_all_ops_ai_features(jsonb, text)
  from public, anon;
grant execute on function public.disable_all_ops_ai_features(jsonb, text)
  to authenticated;
grant execute on function public.disable_all_ops_ai_features(jsonb, text)
  to service_role;

-- ------------------------------------------------------------
-- 14. Route 変更 / Rollback
-- ------------------------------------------------------------
create or replace function public.preview_ops_ai_route_change(
  p_feature_key text,
  p_mode text,
  p_primary_provider text,
  p_primary_model text,
  p_fallback_enabled boolean,
  p_fallback_provider text,
  p_fallback_model text,
  p_timeout_ms integer,
  p_max_attempts integer
) returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_row public.ai_feature_routes%rowtype;
  v_issues text[];
begin
  perform public.ai_require('ai.route.write');

  select * into v_row from public.ai_feature_routes
  where feature_key = p_feature_key;
  if not found then
    raise exception 'OPS_AI_FEATURE_NOT_FOUND' using errcode = 'P0002';
  end if;

  v_issues := public.ai_validate_route(
    p_feature_key, p_mode, p_primary_provider, p_primary_model,
    p_fallback_enabled, p_fallback_provider, p_fallback_model);

  if p_timeout_ms is not null
     and (p_timeout_ms < 3000 or p_timeout_ms > 60000) then
    v_issues := array_append(v_issues, 'timeout_out_of_range');
  end if;
  if p_max_attempts is not null
     and (p_max_attempts < 1 or p_max_attempts > 2) then
    v_issues := array_append(v_issues, 'attempts_out_of_range');
  end if;

  return jsonb_build_object(
    'featureKey', p_feature_key,
    'currentVersion', v_row.current_version,
    'before', jsonb_build_object(
      'mode', v_row.mode,
      'primaryProvider', v_row.primary_provider_key,
      'primaryModel', v_row.primary_model_key,
      'fallbackEnabled', v_row.fallback_enabled,
      'fallbackProvider', v_row.fallback_provider_key,
      'fallbackModel', v_row.fallback_model_key,
      'timeoutMs', v_row.timeout_ms,
      'maxProviderAttempts', v_row.max_provider_attempts),
    'after', jsonb_build_object(
      'mode', p_mode,
      'primaryProvider', p_primary_provider,
      'primaryModel', p_primary_model,
      'fallbackEnabled', coalesce(p_fallback_enabled, false),
      'fallbackProvider', p_fallback_provider,
      'fallbackModel', p_fallback_model,
      'timeoutMs', coalesce(p_timeout_ms, v_row.timeout_ms),
      'maxProviderAttempts',
        coalesce(p_max_attempts, v_row.max_provider_attempts)),
    'issues', to_jsonb(v_issues),
    'canPublish', array_length(v_issues, 1) is null
  );
end;
$$;

revoke all on function public.preview_ops_ai_route_change(
  text, text, text, text, boolean, text, text, integer, integer)
  from public, anon;
grant execute on function public.preview_ops_ai_route_change(
  text, text, text, text, boolean, text, text, integer, integer)
  to authenticated;
grant execute on function public.preview_ops_ai_route_change(
  text, text, text, text, boolean, text, text, integer, integer)
  to service_role;

create or replace function public.publish_ops_ai_route_change(
  p_feature_key text,
  p_mode text,
  p_primary_provider text,
  p_primary_model text,
  p_fallback_enabled boolean,
  p_fallback_provider text,
  p_fallback_model text,
  p_timeout_ms integer,
  p_max_attempts integer,
  p_reason_code text,
  p_note text,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.ai_feature_routes%rowtype;
  v_version integer;
  v_issues text[];
begin
  perform public.ai_require('ai.route.write');

  if p_reason_code not in ('initial_import', 'model_upgrade',
                           'provider_incident', 'cost_control', 'quality_issue',
                           'manual_disable', 'manual_enable', 'rollback',
                           'maintenance') then
    raise exception 'OPS_AI_INVALID_INPUT' using errcode = '22023';
  end if;

  v_row := public.ai_route_fetch_locked(p_feature_key, p_expected_version);

  v_issues := public.ai_validate_route(
    p_feature_key, p_mode, p_primary_provider, p_primary_model,
    p_fallback_enabled, p_fallback_provider, p_fallback_model);
  if array_length(v_issues, 1) > 0 then
    raise exception 'OPS_AI_ROUTE_INVALID' using errcode = '22023';
  end if;

  update public.ai_feature_routes
  set mode = p_mode,
      primary_provider_key = p_primary_provider,
      primary_model_key = p_primary_model,
      fallback_enabled = coalesce(p_fallback_enabled, false),
      fallback_provider_key = p_fallback_provider,
      fallback_model_key = p_fallback_model,
      timeout_ms = coalesce(p_timeout_ms, timeout_ms),
      max_provider_attempts = coalesce(p_max_attempts, max_provider_attempts),
      current_version = current_version + 1,
      updated_by = auth.uid()
  where feature_key = p_feature_key
  returning current_version into v_version;

  perform public.ai_record_route_version(
    p_feature_key, v_version, p_reason_code, p_note);

  -- 監査には Prompt・Secret を入れない（Model 名と Mode のみ）。
  perform public.log_admin_audit(
    'ai.route_changed', 'success', 'ai_feature_routes', p_feature_key,
    null,
    jsonb_build_object('mode', v_row.mode,
                       'primaryModel', v_row.primary_model_key),
    jsonb_build_object('mode', p_mode, 'primaryModel', p_primary_model,
                       'fallbackModel', p_fallback_model,
                       'reasonCode', p_reason_code, 'version', v_version),
    null, null);

  return jsonb_build_object('version', v_version, 'mode', p_mode);
end;
$$;

revoke all on function public.publish_ops_ai_route_change(
  text, text, text, text, boolean, text, text, integer, integer, text, text,
  integer) from public, anon;
grant execute on function public.publish_ops_ai_route_change(
  text, text, text, text, boolean, text, text, integer, integer, text, text,
  integer) to authenticated;
grant execute on function public.publish_ops_ai_route_change(
  text, text, text, text, boolean, text, text, integer, integer, text, text,
  integer) to service_role;

-- Rollback は過去 Version を上書きせず、**新しい Version として複製する**。
create or replace function public.rollback_ops_ai_route(
  p_feature_key text,
  p_target_version integer,
  p_expected_version integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.ai_feature_routes%rowtype;
  v_target public.ai_route_versions%rowtype;
  v_config jsonb;
  v_version integer;
  v_issues text[];
begin
  perform public.ai_require('ai.route.write');

  v_row := public.ai_route_fetch_locked(p_feature_key, p_expected_version);

  select * into v_target from public.ai_route_versions
  where feature_key = p_feature_key and version = p_target_version;
  if not found then
    raise exception 'OPS_AI_VERSION_NOT_FOUND' using errcode = 'P0002';
  end if;

  v_config := v_target.config_snapshot;

  v_issues := public.ai_validate_route(
    p_feature_key,
    v_config ->> 'mode',
    v_config ->> 'primaryProvider',
    v_config ->> 'primaryModel',
    (v_config ->> 'fallbackEnabled')::boolean,
    v_config ->> 'fallbackProvider',
    v_config ->> 'fallbackModel');
  if array_length(v_issues, 1) > 0 then
    raise exception 'OPS_AI_ROUTE_INVALID' using errcode = '22023';
  end if;

  update public.ai_feature_routes
  set mode = v_config ->> 'mode',
      primary_provider_key = v_config ->> 'primaryProvider',
      primary_model_key = v_config ->> 'primaryModel',
      fallback_enabled =
        coalesce((v_config ->> 'fallbackEnabled')::boolean, false),
      fallback_provider_key = v_config ->> 'fallbackProvider',
      fallback_model_key = v_config ->> 'fallbackModel',
      timeout_ms = coalesce((v_config ->> 'timeoutMs')::integer, timeout_ms),
      max_provider_attempts =
        coalesce((v_config ->> 'maxProviderAttempts')::integer,
                 max_provider_attempts),
      current_version = current_version + 1,
      updated_by = auth.uid()
  where feature_key = p_feature_key
  returning current_version into v_version;

  perform public.ai_record_route_version(
    p_feature_key, v_version, 'rollback',
    'version ' || p_target_version || ' を復元');

  perform public.log_admin_audit(
    'ai.route_rolled_back', 'success', 'ai_feature_routes', p_feature_key,
    null,
    jsonb_build_object('mode', v_row.mode,
                       'primaryModel', v_row.primary_model_key),
    jsonb_build_object('targetVersion', p_target_version,
                       'version', v_version),
    null, null);

  return jsonb_build_object('version', v_version,
                            'restoredFrom', p_target_version);
end;
$$;

revoke all on function public.rollback_ops_ai_route(text, integer, integer)
  from public, anon;
grant execute on function public.rollback_ops_ai_route(text, integer, integer)
  to authenticated;
grant execute on function public.rollback_ops_ai_route(text, integer, integer)
  to service_role;

-- ------------------------------------------------------------
-- 15. Model Catalog の管理
--
-- **Secret / Endpoint の入力欄を作らない（引数にも無い）。**
-- ------------------------------------------------------------
create or replace function public.create_ops_ai_model(
  p_provider_key text,
  p_model_key text,
  p_display_name text,
  p_capabilities text[]
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
begin
  perform public.ai_require('ai.route.write');

  -- 新規は必ず unverified・選択不可で作る（active 扱いにしない）。
  insert into public.ai_model_catalog (
    provider_key, model_key, display_name, capabilities,
    lifecycle_status, is_selectable
  ) values (
    p_provider_key, p_model_key, p_display_name,
    coalesce(p_capabilities, '{}'), 'unverified', false
  )
  returning id into v_id;

  perform public.log_admin_audit(
    'ai.model_created', 'success', 'ai_model_catalog',
    p_provider_key || '/' || p_model_key, null, null,
    jsonb_build_object('lifecycleStatus', 'unverified',
                       'capabilities', to_jsonb(coalesce(p_capabilities, '{}'))),
    null, null);

  return jsonb_build_object('id', v_id, 'lifecycleStatus', 'unverified');
end;
$$;

revoke all on function public.create_ops_ai_model(text, text, text, text[])
  from public, anon;
grant execute on function public.create_ops_ai_model(text, text, text, text[])
  to authenticated;
grant execute on function public.create_ops_ai_model(text, text, text, text[])
  to service_role;

-- lifecycle の変更。**active 化は Health 成功済みのときだけ許す。**
create or replace function public.set_ops_ai_model_status(
  p_provider_key text,
  p_model_key text,
  p_lifecycle_status text,
  p_is_selectable boolean
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.ai_model_catalog%rowtype;
begin
  perform public.ai_require('ai.route.write');

  if p_lifecycle_status not in ('unverified', 'active', 'candidate',
                                'deprecated', 'blocked') then
    raise exception 'OPS_AI_INVALID_INPUT' using errcode = '22023';
  end if;

  select * into v_row from public.ai_model_catalog
  where provider_key = p_provider_key and model_key = p_model_key
  for update;
  if not found then
    raise exception 'OPS_AI_MODEL_NOT_FOUND' using errcode = 'P0002';
  end if;

  -- **未検証（Health 未成功）の Model を active にしない。**
  if p_lifecycle_status in ('active', 'candidate')
     and v_row.verified_at is null then
    raise exception 'OPS_AI_MODEL_NOT_VERIFIED' using errcode = '22023';
  end if;

  update public.ai_model_catalog
  set lifecycle_status = p_lifecycle_status,
      is_selectable = coalesce(p_is_selectable, false)
        and p_lifecycle_status in ('active', 'candidate')
  where id = v_row.id;

  perform public.log_admin_audit(
    'ai.model_status_changed', 'success', 'ai_model_catalog',
    p_provider_key || '/' || p_model_key, null,
    jsonb_build_object('lifecycleStatus', v_row.lifecycle_status,
                       'isSelectable', v_row.is_selectable),
    jsonb_build_object('lifecycleStatus', p_lifecycle_status,
                       'isSelectable', coalesce(p_is_selectable, false)),
    null, null);

  return jsonb_build_object('lifecycleStatus', p_lifecycle_status);
end;
$$;

revoke all on function public.set_ops_ai_model_status(
  text, text, text, boolean) from public, anon;
grant execute on function public.set_ops_ai_model_status(
  text, text, text, boolean) to authenticated;
grant execute on function public.set_ops_ai_model_status(
  text, text, text, boolean) to service_role;

-- 価格の設定。**推測値を入れない**ため出典と適用日を必須にする。
create or replace function public.set_ops_ai_model_pricing(
  p_provider_key text,
  p_model_key text,
  p_input_cost_micros_per_million bigint,
  p_output_cost_micros_per_million bigint,
  p_currency text,
  p_effective_at timestamptz,
  p_source text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.ai_model_catalog%rowtype;
begin
  perform public.ai_require('ai.cost.write');

  select * into v_row from public.ai_model_catalog
  where provider_key = p_provider_key and model_key = p_model_key
  for update;
  if not found then
    raise exception 'OPS_AI_MODEL_NOT_FOUND' using errcode = 'P0002';
  end if;

  -- 値・通貨・適用日・出典がすべて必要（部分入力を許さない）。
  if p_input_cost_micros_per_million is null
     or p_output_cost_micros_per_million is null
     or p_currency is null or p_effective_at is null
     or p_source is null or length(p_source) = 0 then
    raise exception 'OPS_AI_PRICING_INCOMPLETE' using errcode = '22023';
  end if;
  if p_input_cost_micros_per_million < 0
     or p_output_cost_micros_per_million < 0 then
    raise exception 'OPS_AI_INVALID_INPUT' using errcode = '22023';
  end if;

  update public.ai_model_catalog
  set input_cost_micros_per_million = p_input_cost_micros_per_million,
      output_cost_micros_per_million = p_output_cost_micros_per_million,
      pricing_currency = p_currency,
      pricing_effective_at = p_effective_at,
      pricing_source = left(p_source, 60)
  where id = v_row.id;

  perform public.log_admin_audit(
    'ai.pricing_updated', 'success', 'ai_model_catalog',
    p_provider_key || '/' || p_model_key, null,
    jsonb_build_object('pricingConfigured',
                       v_row.input_cost_micros_per_million is not null),
    jsonb_build_object('pricingConfigured', true, 'currency', p_currency),
    null, null);

  return jsonb_build_object('pricingConfigured', true);
end;
$$;

revoke all on function public.set_ops_ai_model_pricing(
  text, text, bigint, bigint, text, timestamptz, text) from public, anon;
grant execute on function public.set_ops_ai_model_pricing(
  text, text, bigint, bigint, text, timestamptz, text) to authenticated;
grant execute on function public.set_ops_ai_model_pricing(
  text, text, bigint, bigint, text, timestamptz, text) to service_role;

-- ------------------------------------------------------------
-- 16. Retention / 日次集計
-- ------------------------------------------------------------
create or replace function public.aggregate_ai_daily_usage(p_date date)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_target date := coalesce(p_date, (now() - interval '1 day')::date);
  v_count integer := 0;
begin
  -- provider_key / model_key は NULL になりうる（mock / disabled）。
  -- Postgres の unique 制約では NULL 同士が衝突しないため、
  -- on conflict に頼らず対象日の行を作り直す（再実行しても重複しない）。
  delete from public.ai_daily_usage_aggregates where usage_date = v_target;

  insert into public.ai_daily_usage_aggregates (
    usage_date, feature_key, provider_key, model_key,
    request_count, success_count, fallback_count, error_count,
    input_tokens, output_tokens, estimated_cost_micros,
    p50_latency_ms, p95_latency_ms
  )
  select v_target, l.feature_key, l.provider_key, l.model_key,
         count(*)::integer,
         count(*) filter (where l.outcome in ('success', 'mock_success',
                                              'fallback_success'))::integer,
         count(*) filter (where l.is_fallback)::integer,
         count(*) filter (where l.outcome in ('provider_error', 'timeout',
                                              'invalid_response',
                                              'internal_error',
                                              'fallback_failed'))::integer,
         coalesce(sum(l.input_tokens), 0)::bigint,
         coalesce(sum(l.output_tokens), 0)::bigint,
         sum(l.estimated_cost_micros),
         percentile_disc(0.5) within group (order by l.latency_ms),
         percentile_disc(0.95) within group (order by l.latency_ms)
  from public.ai_provider_request_logs l
  where l.created_at >= v_target and l.created_at < v_target + 1
  group by l.feature_key, l.provider_key, l.model_key
  on conflict (usage_date, feature_key, provider_key, model_key)
  do update set
    request_count = excluded.request_count,
    success_count = excluded.success_count,
    fallback_count = excluded.fallback_count,
    error_count = excluded.error_count,
    input_tokens = excluded.input_tokens,
    output_tokens = excluded.output_tokens,
    estimated_cost_micros = excluded.estimated_cost_micros,
    p50_latency_ms = excluded.p50_latency_ms,
    p95_latency_ms = excluded.p95_latency_ms;

  get diagnostics v_count = row_count;
  return jsonb_build_object('date', v_target, 'rows', v_count);
end;
$$;

revoke all on function public.aggregate_ai_daily_usage(date)
  from public, anon, authenticated;
grant execute on function public.aggregate_ai_daily_usage(date)
  to service_role;

-- Retention: raw 30 日 / health 90 日 / aggregates 13 か月。
-- **Route versions と Audit は削除しない。**
create or replace function public.cleanup_ai_ops_data()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_logs integer;
  v_health integer;
  v_aggregates integer;
begin
  delete from public.ai_provider_request_logs
  where created_at < now() - interval '30 days';
  get diagnostics v_logs = row_count;

  delete from public.ai_health_checks
  where created_at < now() - interval '90 days';
  get diagnostics v_health = row_count;

  delete from public.ai_daily_usage_aggregates
  where usage_date < (now() - interval '13 months')::date;
  get diagnostics v_aggregates = row_count;

  return jsonb_build_object(
    'deletedRequestLogs', v_logs,
    'deletedHealthChecks', v_health,
    'deletedAggregates', v_aggregates
  );
end;
$$;

revoke all on function public.cleanup_ai_ops_data()
  from public, anon, authenticated;
grant execute on function public.cleanup_ai_ops_data() to service_role;
