# CLOSETTA Ops Gap Analysis（既存実装の監査結果）

作成: Phase OPS-0
基準コミット: `12c35ac`
監査対象: `pubspec.yaml` / `lib/` / `test/` / `supabase/migrations/` /
`supabase/functions/` / `docs/` / `.github/` / `codemagic.yaml` / `.env.example` / `.gitignore`

分類: `existing_reusable` / `existing_needs_extension` / `missing` / `duplicate` /
`security_risk` / `external_configuration` / `future_phase`

---

## 0. 監査で確定した事実

| 項目 | 結果 |
| --- | --- |
| 最新 migration | `0027_user_consents.sql` → 新規は **`0028`** |
| Node プロジェクト | **存在しない**（`package.json` なし）→ `ops/` を新設。重複なし |
| Package Manager | 既存なし。`.gitignore` に `*.lock` があり `yarn.lock` が無視されるため **npm**（`package-lock.json`）を選択 |
| `.github/` | **存在しない**（CI は `codemagic.yaml` のみ） |
| Edge Functions | 24 個（`_shared` を除く） |
| Flutter 管理画面 | 監査時点では `lib/features/admin/screens/*.dart` 2 画面 + `ai_provider_admin_screen.dart`。**Phase OPS-MIGRATE-ADMIN で全撤去済み** |
| 管理者系テスト | `admin_broadcast_guardrail_test.dart` / `admin_dashboard_test.dart` / `admin_test_push_guardrail_test.dart` / `ai_provider_admin_test.dart` |
| Supabase MFA | **未使用**（`lib/` に `auth.mfa` の参照なし） |
| Error ID 実装 | **存在しない**（`errorId` / `error_id` の参照なし） |
| CORS | 全 Edge Function が `Access-Control-Allow-Origin: *`。認可は JWT で行う |
| アプリ Version | `pubspec.yaml` `1.0.0+1` / `AppConstants.appVersion = '1.0.0'`（単一ソース検査テストあり） |

---

## 1. 管理者基盤

| 項目 | 現在のファイル | Schema / API | 再利用方法 | 変更要否 | リスク | Phase |
| --- | --- | --- | --- | --- | --- | --- |
| `admin_users` | `supabase/migrations/0016_admin_dashboard.sql` | `user_id` PK / `role`(owner,support,readonly) / `created_at` / `created_by`。RLS 有効、SELECT self のみ、書き込みポリシーなし | Ops の Role 基盤としてそのまま使う | **existing_needs_extension**：`is_active` / `display_name` / `updated_at` 追加、role の CHECK 拡張 | 低（既定値で既存行は無変更） | OPS-1 |
| `is_admin()` | 同上 | security definer / `search_path=public` / authenticated に grant | 既存 RLS（0025・0026）が依存。互換維持必須 | **existing_needs_extension**：`is_active` を見るよう強化（既定 true のため互換） | 低 | OPS-1 |
| Permission カタログ | — | — | — | **missing** | 中 | OPS-1 |
| AAL / MFA 強制 | — | Supabase Auth の MFA を未使用 | — | **missing** | 高（パスワード窃取だけで管理操作が通る） | OPS-1 |
| 監査ログ | — | 監査テーブルなし | — | **missing** | 高（管理操作が追跡不能） | OPS-1 |
| 管理者一覧の取得 | — | `admin_users` は self SELECT のみ | 集計は security definer で行う | **missing** → `get_ops_dashboard_summary()` | 低 | OPS-1 |
| Flutter 管理ダッシュボード | ~~`lib/features/admin/screens/admin_dashboard_screen.dart`~~ | `admin-dashboard-summary` Edge Function を呼んでいた | **OPS-MIGRATE-ADMIN で削除**。Edge Function は Ops 用に残し `dashboard.read` + AAL2 必須へ | 削除済み | — | OPS-MIGRATE-ADMIN |
| Flutter テスト Push 画面 | ~~`lib/features/admin/screens/admin_test_notification_screen.dart`~~ | `send-admin-test-notification` | **OPS-MIGRATE-ADMIN で削除**。Ops の `/notifications` が正本 | 削除済み | — | OPS-MIGRATE-ADMIN |
| 管理画面の重複 | ~~Flutter 管理画面~~ と Ops Dashboard | 同じ `admin_users` を参照していた | **duplicate（解消済み）**。OPS-MIGRATE-ADMIN で Flutter 側を撤去し Ops へ一本化 | 解消済み | — | OPS-MIGRATE-ADMIN |

### `admin-dashboard-summary` の管理者確認パターン（再利用）

```text
Authorization: Bearer <JWT>
 → authClient.auth.getUser(jwt) で本人確認
 → service_role で admin_users を再確認
 → 無ければ 403
 → 集計のみ返す（PII なし）
```

この「JWT 本人確認 → サーバー側で admin 再確認 → 403」は Ops でも同じ思想を
RPC 側（`get_current_admin_context()`）で踏襲した。

---

## 2. 通知基盤

| 項目 | 現在のファイル | 内容 | 分類 | Phase |
| --- | --- | --- | --- | --- |
| `device_push_tokens` | `0024_push_notifications.sql` | 端末トークン。RLS で本人のみ | **existing_reusable** | — |
| `notification_settings` | `0024` / `0026` | 受信設定。`announcement_enabled` で宣伝と重要通知を分離 | **existing_reusable** | — |
| `notification_jobs` | `0024` / `0026` | ジョブキュー。`notification_type` に `admin_broadcast` を許可 | **existing_reusable** | — |
| `notification_broadcasts` | `0026_notification_broadcasts.sql` | `idempotency_key` unique / RLS は `auth.uid() = created_by and public.is_admin()` の SELECT のみ | **existing_reusable** | — |
| `increment_broadcast_counters()` | `0026` | security definer / `public, anon, authenticated` から revoke | **existing_reusable** | — |
| `enqueue-admin-broadcast-notification` | `supabase/functions/.../index.ts` | JWT 本人確認・admin 再確認・dryRun・idempotency key・Rate Limit・日次上限・429・Deep Link allowlist・Queue 投入のみ（FCM を直接叩かない） | **existing_reusable**（弱めない） | — |
| `send-notification-jobs` | 同上 | 実配信ワーカー | **existing_reusable** | — |
| Ops からの配信 UI | — | — | **future_phase**（OPS-NOTIFY）。Permission `notification.read/preview/send` だけ先に定義 | OPS-NOTIFY |

**確認**：Ops は `notification_*` に一切書き込まない。既存の安全策（冪等・Rate
Limit・allowlist・dryRun）はコード変更なしで維持されている。

---

## 3. 課金基盤

| 項目 | 現在のファイル | 内容 | 分類 | Phase |
| --- | --- | --- | --- | --- |
| `subscriptions` | `0022_revenuecat_subscription.sql` | RevenueCat 由来のプラン状態 | **existing_reusable** | — |
| `revenuecat_webhook_events` | 同上 | Webhook 冪等用 | **existing_reusable** | — |
| `revenuecat-webhook` | `supabase/functions/revenuecat-webhook/index.ts` | 署名検証 + service_role | **existing_reusable**（触らない） | — |
| `sync-revenuecat-subscription` | 同上 | 購入後の反映 | **existing_reusable** | — |
| 返金・プラン手動変更 | — | — | **future_phase**。`billing.read` / `refund.approve` のみ定義 | 後続 |
| RevenueCat 本番 Offering | — | — | **external_configuration**（未確認） | — |

---

## 4. AI Provider 管理

| 項目 | 現在のファイル | 内容 | 分類 | Phase |
| --- | --- | --- | --- | --- |
| API Key | Supabase Edge Secrets（`GEMINI_API_KEY`） | **正本は Secrets のまま。DB へ移していない** | **existing_reusable** | — |
| Model 選択 | ~~Env（`GEMINI_MODEL` 等）~~ → `ai_feature_routes` | **OPS-6 で Runtime Config へ移行**。Env に残るのは `GEMINI_API_VERSION` のみ | **modified** | OPS-6 |
| `ai-provider-health` | `supabase/functions/ai-provider-health/index.ts` | **OPS-6 で拡張**。body は `{featureKey, checkType}` のみ。Model は DB から解決 | **modified** | OPS-6 |
| ~~`ai_provider_admin_screen.dart`~~ | `lib/features/settings/screens/` | 状態表示のみだった | **OPS-MIGRATE-ADMIN で削除**。`ai-provider-health` は残し `ai.read` + AAL2 必須へ | 削除済み |
| Ops からの Model / Mode 変更 | `ops/src/features/ai/` | **OPS-6 で実装**。Kill Switch / ルーティング変更 / Rollback / Health / Model カタログ | **実装済み** | OPS-6 |
| Ops からの Secret 変更 | — | **作らない**。入力欄も API も存在しない | 対象外 | — |
| AI キーのブラウザ露出 | — | Ops は Secrets を読まない。Runtime Config も Secret を返さない | 対策済み | — |

---

## 5. AI クレジット / 広告

| 項目 | ファイル | 分類 |
| --- | --- | --- |
| `user_credit_balances` / `credit_transactions` | `0009` 系 | **existing_reusable** |
| `consume-ai-credit` / `refund-ai-credit` / `grant-reward-credit` | `supabase/functions/` | **existing_reusable** |
| `admob_ssv_transactions` / `ad_reward_sessions` | `0023_admob_reward_ssv.sql` | **existing_reusable** |

Ops はいずれにも書き込まない。

---

## 6. Feature Flag / Error ID

| 項目 | 現在 | 分類 | 対応 |
| --- | --- | --- | --- |
| Feature Flag | `lib/config/feature_flags.dart` の **コンパイル時定数**。DB フラグではない | **existing_reusable** | Ops からは変更できない（設計どおり）。System 画面に「コード定数のため Ops から変更不可」と表示 |
| Error ID | 実装なし | **missing** | 今回は Ops 側のエラー表示に固定コードを使うのみ。アプリ横断の Error ID 体系は **future_phase** |

---

## 7. security_risk

| # | 内容 | 現状 | 対応 |
| --- | --- | --- | --- |
| S1 | 全 Edge Function の CORS が `*` | 認可は JWT で行うため権限昇格には直結しない | 今回は既存挙動を変えない（弱めないが強めもしない）。Origin 制限は後続Phase |
| S2 | MFA 未使用のまま管理操作ができた | AAL2 必須化で解消 | OPS-1 で対応済み |
| S3 | 管理操作の監査記録がない | `admin_audit_logs` で解消 | OPS-1 で対応済み |
| S4 | 管理者の無効化手段がない（削除しかない） | `is_active` で解消 | OPS-1 で対応済み |
| S5 | `.env` がリポジトリに追跡されている | dotenv アセットとして意図的。本番 Secret は入っていない | 現状維持。`ops/.env` は `.gitignore` 対象 |

---

## 8. external_configuration（コードでは完了にできない）

| # | 項目 | 状態 |
| --- | --- | --- |
| E1 | Cloudflare Access（`ops.closetta.net`）の Application / Policy | **未確認** |
| E2 | Ops のホスティングと CSP / セキュリティヘッダ | **未確認**（ホスティング未確定） |
| E3 | Supabase 本番への `0028` migration 適用 | **未確認** |
| E4 | 管理者アカウントへの TOTP 登録 | **未確認** |
| E5 | `admin_users` への本番管理者行の投入・Role 割当 | **未確認**（SQL / Dashboard から実施） |
| E6 | Break-glass アカウントの運用 | **未確認** |
| E7 | Supabase 本番への `0031` / `0032` migration 適用 | **未実施** |
| E8 | 問い合わせ Edge Function 5 種のデプロイ | **未実施** |
| E9 | 返信通知のメール Provider 設定 | **未実施** |
| E10 | `support_reply` Push の実配信 | **未実施** |
| E11 | `0033` の適用と問い合わせ通知 Worker のデプロイ | **未実施** |
| E12 | `SUPPORT_NOTIFICATION_CRON_TOKEN` の設定と Cron 稼働 | **未実施** |
| E13 | Guest 問い合わせへのメール通知 | **未実装**（後続 Phase） |
| E14 | `0034` の適用と障害系 Edge Function 2 種のデプロイ | **未実施** |
| E15 | `INCIDENT_CRON_TOKEN` の設定と予定メンテナンス Cron 稼働 | **未実施** |
| E16 | 実端末でのサービス状況（Remote Status）確認 | **未確認** |
| E17 | 外部監視サービス連携・自動障害検知 | **未実装**（後続 Phase） |
| E18 | `0035` の適用と `revenuecat-webhook` の再デプロイ | **未実施** |
| E19 | `ops-reconcile-revenuecat-subscription` のデプロイ | **未実施** |
| E20 | RevenueCat Dashboard の Webhook / Entitlement 設定 | **未確認** |
| E21 | Sandbox 購入・復元の実機確認 | **未確認** |
| E22 | 実ストア返金の運用開始 | **未実施**（自動返金は**未実装**） |

---

## 9. future_phase

| 機能 | 先に確保したもの |
| --- | --- |
| ~~FAQ CMS（OPS-2）~~ | **実装済み**。`0031_ops_faq_cms.sql` + Ops `/faq` + Flutter FAQ + 同梱 FAQ。**本番適用は未実施** |
| ~~問い合わせ通知（OPS-3.1）~~ | **実装済み**。`0033_support_ticket_notifications.sql` + 通知 Outbox + Worker + 未読 UI。**Push 実配信未確認・Guest メール通知は未実装** |
| ~~Ticket（OPS-3）~~ | **実装済み**。`0032_ops_support_tickets.sql` + Edge Function 5 種 + Ops `/tickets` + Flutter サポート導線。**Supabase 本番適用・Edge Function Deploy・メール通知・Push 実配信は未実施** |
| 通知センター（OPS-NOTIFY） | Route `/notifications`、`notification.read` / `preview` / `send` |
| ~~Incident（OPS-4）~~ | **実装済み**。`0034_ops_incident_status.sql` + Ops `/incidents` + 公開 Snapshot + Flutter サービス状況・告知バナー。**本番適用・Edge Deploy・Cron・実端末確認は未実施** |
| ~~課金・返金（OPS-5）~~ | **実装済み**。`0035_ops_billing_revenuecat.sql` + Ops `/billing` + Webhook 再処理修正 + 返金申請ワークフロー。**本番適用・Edge Deploy・Sandbox 購入・実返金は未実施。返金実行は未実装** |
| ~~AI Gateway（OPS-6）~~ | **実装済み**。`0036_ops_ai_gateway.sql` + Ops `/ai` + Runtime Config + Kill Switch + Fallback + Model カタログ + Health + 品質/コスト監視。**本番適用・Edge Deploy・Cron 設定・Gemini 実 API での Health / Smoke Test・実 AI ルーティング切り替えは未実施** |
| ~~リリース管理（OPS-7）~~ | **実装済み**。`0037_ops_release_management.sql` + Ops `/releases` + リリース台帳 / チェックリスト / 承認 / ストア公開確認 / 更新ポリシー + 公開 Snapshot + Flutter の更新案内・新機能画面。**本番適用・Edge Deploy・Store API 連携・実端末更新確認は未実施。Store API 連携は実装しない** |
| ~~管理者管理 UI（OPS-8）~~ | **実装済み**。`0038_ops_admin_management.sql` + Edge Function 7 種 + Ops `/settings` + 招待 / Role 変更 / 二者承認 / 緊急無効化 / 再有効化 / MFA 復旧 / アクセスレビュー / 読み取り専用 Permission Matrix。**本番適用・Edge Deploy・招待メール実送信・Auth Ban・実 MFA 復旧は未実施。管理者無効化と Auth User 削除は別物** |

「未実装」表示の Route は残っていない（`FUTURE_PAGES` は空）。
後続 Phase 用の機能は Route ごと用意していない。

> **Supabase 本番適用・Edge Function Deploy・メール通知・Push 実配信は未実施。**
> コード実装完了と本番利用可能を混同しないこと。
