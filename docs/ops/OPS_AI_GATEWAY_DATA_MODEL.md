# CLOSETTA AI Gateway データモデル（OPS-6）

作成: Phase OPS-6 / migration `supabase/migrations/0036_ops_ai_gateway.sql`

> **AI の API Key は Supabase Edge Secrets が正本。DB にも Ops にも保存しない。**
> **ルーティング変更は Secret の変更ではない。**
> **推定コストは実請求額ではない。**
> **Supabase 本番適用・Edge Deploy・実 AI 切り替えは未実施。**

このファイルに **API Key・Prompt・AI 出力・実 User ID を書かないこと。**

---

## 1. 全体像

```text
Flutter ──► Edge Function ──► get_ai_runtime_config(feature_key)  [service_role]
                │                        │
                │                        └─ mode / primary / fallback /
                │                           timeout / attempts / version
                │                           （Secret・Pricing・Endpoint は返さない）
                │
                ├─ disabled → Provider を呼ばず固定エラー（Credit 消費・画像送信の前）
                ├─ Primary 呼び出し（最大 1 回）
                ├─ 必要時 Fallback（最大 1 回。合計 2 回まで）
                └─ record_ai_request_log(...)  [service_role]
                          （Prompt・画像・出力・User ID・Item ID を渡さない）

CLOSETTA Ops ──► get_ops_ai_*  /  disable_* / enable_* / publish_* / rollback_*
                （すべて security definer RPC。AAL2 + Permission + Audit）
```

---

## 2. テーブル

### 2.1 `ai_model_catalog`

| 列 | 型 | 説明 |
| --- | --- | --- |
| `provider_key` | text | 現状 `gemini` のみ（CHECK） |
| `model_key` | text | `^[a-z0-9][a-z0-9._-]{1,63}$` |
| `display_name` | text | 表示名（任意） |
| `capabilities` | text[] | `text` / `image_input` / `json_schema` / `grounding` |
| `lifecycle_status` | text | `unverified` / `candidate` / `active` / `deprecated` / `blocked` |
| `is_selectable` | boolean | ルーティングで選べるか |
| `max_input_tokens` / `max_output_tokens` | int | 参考値（任意） |
| `input_cost_micros_per_million` | bigint | 単価。**推測値を入れない** |
| `output_cost_micros_per_million` | bigint | 同上 |
| `pricing_currency` | text | 通貨 |
| `pricing_effective_at` | timestamptz | 適用日時 |
| `pricing_source` | text | 出典 |
| `verified_at` | timestamptz | Health 成功時に更新される |

制約:

- `ai_model_pricing_complete` … 単価・通貨・適用日・出典は **all-or-nothing**
- `ai_model_selectable_requires_active` … `is_selectable` は `active` / `candidate` のみ
- `ai_validate_capabilities()` トリガー … 許可外 Capability を拒否

**API Key / Endpoint / URL の列は存在しない。**

初期データ（監査で確認したコード上の Model 文字列のみ）:

| Model | lifecycle | is_selectable | pricing |
| --- | --- | --- | --- |
| `gemini-2.0-flash` | `unverified` | false | 未設定 |
| `gemini-2.5-flash` | `unverified` | false | 未設定 |
| `gemini-2.5-flash-lite` | `unverified` | false | 未設定 |

**価格を推測して Seed していない。** Health 成功と単価登録は運用側の作業。

### 2.2 `ai_feature_routes`

| 列 | 説明 |
| --- | --- |
| `feature_key` (PK) | `ai_outfit` / `image_tagging` / `trend_dictionary_update` |
| `mode` | `enabled` / `mock` / `disabled` |
| `primary_provider_key` / `primary_model_key` | Primary |
| `fallback_enabled` / `fallback_provider_key` / `fallback_model_key` | Fallback |
| `timeout_ms` | 3000〜60000 |
| `max_provider_attempts` | 1〜2（**3 以上を DB が拒否する**） |
| `current_version` | Optimistic Lock のキー |

制約:

- `ai_route_enabled_requires_primary`
- `ai_route_fallback_differs` … Fallback は Primary と別 Model
- `ai_route_fallback_requires_model`
- `ai_route_mock_supported` … `ai_feature_supports_mock()` が true の Feature のみ

`ai_feature_supports_mock()` は監査結果に基づき **`ai_outfit` と `image_tagging` だけ** true を返す。
`trend_dictionary_update` にあるのは `dryRun` であってモックではないため false。

初期値は既存 Edge Function の Env 既定をそのまま取り込み、**Fallback は無効**にしてある。

### 2.3 `ai_route_versions`

不変・追記のみ。`(feature_key, version)` が unique。

`config_snapshot` に入るのは mode / provider / model / timeout / attempts のみ。
**Secret・Prompt・User 情報は入らない。** Rollback は過去行を上書きせず、
新しい version として複製する。

### 2.4 `ai_provider_request_logs`

| 列 | 説明 |
| --- | --- |
| `request_hash` | **SHA-256 hex のみ**（`^[0-9a-f]{64}$` の CHECK）。平文 Request ID は入らない |
| `feature_key` / `route_version` / `mode` | 対象 |
| `provider_key` / `model_key` | 実際に呼んだ Model |
| `attempt_no` | 1〜2（CHECK） |
| `is_fallback` | Fallback 試行か |
| `outcome` | 11 値の allowlist |
| `error_code` | `^[a-z][a-z0-9_]{0,39}$` |
| `latency_ms` / `input_tokens` / `output_tokens` | 計測値 |
| `estimated_cost_micros` | 単価が揃うときだけ計算される（それ以外は NULL） |
| `credit_consumed` / `credit_refunded` | Credit の扱い |

**存在しない列**: Prompt / 画像 / base64 / AI 出力 / User ID / Item ID /
Wardrobe ID / メール / IP / JWT / API Key / URL。

RLS は有効だが **SELECT ポリシーを作っていない**。ブラウザからは読めず、
集計 RPC（`get_ops_ai_overview`）経由でのみ数字を見る。

### 2.5 `ai_health_checks`

`feature_key` / `provider_key` / `model_key` / `check_type` / `status` /
`reason_code` / `latency_ms` / `requested_by`。

**応答本文の列は無い。** `status = 'ok'` のとき
`ai_model_catalog.verified_at` が更新される（active 化は別操作）。

### 2.6 `ai_daily_usage_aggregates`

`(usage_date, feature_key, provider_key, model_key)` が unique。
件数・成功数・Fallback 数・エラー数・Token・推定コスト・p50 / p95。

---

## 3. 既存テーブルへの追加

- `admin_permissions` に `ai.health.run` / `ai.cost.write` を追加
  （`ai.read` / `ai.route.write` は 0028 で定義済み）
- `trend_update_runs.status` の CHECK に `blocked` / `skipped` を追加
  （Kill Switch で停止中のときに、辞書を壊さず履歴だけ残すため）

---

## 4. RLS とアクセス経路

| テーブル | ブラウザ SELECT | 書き込み |
| --- | --- | --- |
| `ai_model_catalog` | `has_admin_permission('ai.read')` | RPC のみ |
| `ai_feature_routes` | 同上 | RPC のみ |
| `ai_route_versions` | 同上 | RPC のみ |
| `ai_health_checks` | 同上 | RPC のみ |
| `ai_daily_usage_aggregates` | 同上 | RPC のみ |
| `ai_provider_request_logs` | **不可（ポリシー無し）** | service_role のみ |

INSERT / UPDATE / DELETE のブラウザ用ポリシーは **1 つも作っていない。**

---

## 5. 主な RPC

### 5.1 Runtime（service_role 専用）

| RPC | 用途 |
| --- | --- |
| `get_ai_runtime_config(feature_key)` | mode / primary / fallback / timeout / attempts / version / capabilities |
| `record_ai_request_log(...)` | 安全な Request Log。単価が揃うときだけ推定コストを計算 |
| `record_ai_health_check(...)` | 内部ヘルパー（Cron 等） |
| `check_ai_smoke_rate_limit(...)` | 1 Model 5 分 1 回 / 管理者 1 時間 30 回 |

`get_ai_runtime_config` が返さないもの: **Secret / Pricing / Admin ID /
Change Note / Prompt / Endpoint。**

### 5.2 Health（呼び出し元 JWT）

| RPC | Permission |
| --- | --- |
| `begin_ops_ai_health_check(feature_key, check_type)` | metadata: `ai.read` または `ai.health.run` / smoke_test: `ai.health.run` |
| `finish_ops_ai_health_check(...)` | 同上。結果記録 + Audit |

Model は **必ずこの RPC が DB から解決する**。Edge Function の Body で
任意 Model・任意 Endpoint・任意 Prompt・API Key を受け取らない。

### 5.3 Ops 参照

`get_ops_ai_overview()` / `get_ops_ai_feature(feature_key)` /
`get_ops_ai_models()` / `get_ops_ai_health_history(limit)` /
`get_ops_ai_route_history(limit)`。

`get_ops_ai_models()` は **価格の実値を返さない**。返すのは
`pricingConfigured`（真偽）と通貨・適用日のみ。

### 5.4 Kill Switch / Route 変更

| RPC | 要件 |
| --- | --- |
| `disable_ops_ai_feature(feature_key, expected_version, reason_code)` | `ai.route.write` + AAL2 + Lock + Version + Audit |
| `enable_ops_ai_feature(feature_key, expected_version, target_mode)` | 同上。`enabled` は Model が公開可能なときのみ |
| `disable_all_ops_ai_features(expected_versions, reason_code)` | **owner のみ** |
| `preview_ops_ai_route_change(...)` | 差分と問題コードを返すだけ（書き込まない） |
| `publish_ops_ai_route_change(..., expected_version)` | 検証を通ったときだけ公開 |
| `rollback_ops_ai_route(feature_key, target_version, expected_version)` | 新 Version として複製 |

### 5.5 Model カタログ

| RPC | 挙動 |
| --- | --- |
| `create_ops_ai_model(...)` | **必ず `unverified`** で作る |
| `set_ops_ai_model_status(...)` | `verified_at` が NULL なら `OPS_AI_MODEL_NOT_VERIFIED` |
| `set_ops_ai_model_pricing(...)` | 単価・通貨・適用日・出典が揃わないと `OPS_AI_PRICING_INCOMPLETE` |

### 5.6 保持期限

| RPC | 対象 |
| --- | --- |
| `aggregate_ai_daily_usage(date)` | 日次集計 |
| `cleanup_ai_ops_data()` | Raw 30 日 / Health 90 日 / 集計 13 か月 |

**Route Version と Audit Log は削除しない。**

---

## 6. 未実施

- Supabase 本番への 0036 適用
- Edge Function の本番デプロイ
- `AI_OPS_CRON_TOKEN` の設定と Cron 稼働
- Gemini 実 API での Health / Smoke Test
- Model の稼働可への昇格と単価登録
- 実 AI ルーティング切り替えの確認
