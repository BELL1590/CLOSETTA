# CLOSETTA 設計書（全体統合版）

最終更新: 2026-12-16
対象 Commit: `c59442a11c9fd4654ffb052c1b47962d470c615a`
Repository: `BELL1590/CLOSETTA`

> このドキュメントは `docs/` 以下に分散している 100 本以上の仕様書・データモデル・
> Runbook を 1 本に統合した **設計の全体像**です。各論の詳細は末尾 §16 の索引から
> 元ドキュメントを参照してください。数値はすべてリポジトリ実測値です。

---

## 目次

1. [サービス概要](#1-サービス概要)
2. [スコープと禁止事項](#2-スコープと禁止事項)
3. [システム全体構成](#3-システム全体構成)
4. [Flutter アプリ設計](#4-flutter-アプリ設計)
5. [データベース設計](#5-データベース設計)
6. [セキュリティ設計（RLS / 権限）](#6-セキュリティ設計rls--権限)
7. [Edge Functions 設計](#7-edge-functions-設計)
8. [AI 設計](#8-ai-設計)
9. [課金・クレジット・制限設計](#9-課金クレジット制限設計)
10. [天気連動設計](#10-天気連動設計)
11. [Ops Web（運営管理画面）設計](#11-ops-web運営管理画面設計)
12. [通知設計](#12-通知設計)
13. [リリース管理設計](#13-リリース管理設計)
14. [品質保証・CI 設計](#14-品質保証ci-設計)
15. [環境・デプロイ設計](#15-環境デプロイ設計)
16. [ドキュメント索引](#16-ドキュメント索引)

---

## 1. サービス概要

**CLOSETTA / クローゼッタ** は、クローゼット管理・AI コーデ提案・天気連動・
買いすぎ防止を 1 つにしたスマートフォンアプリ。

手持ちの服・靴・バッグ・小物を登録すると、今日の天気に合わせて
**登録済みアイテムだけ**で AI がコーデを提案する。着用記録から
「1 回あたり着用コスト」を可視化し、購入予定メモ・買い物前チェックで
買いすぎを防ぐ。

### 1.1 中核となる価値

| 価値 | 実現手段 |
| --- | --- |
| 手持ち服の可視化 | クローゼット登録（写真・金額・天候タグ） |
| 着る服に迷わない | 天気・気温連動の AI コーデ提案 |
| 買いすぎない | 購入予定メモ / 買い物前チェック / 着用単価 |
| 続けられる | 着用記録 / 共有カード / Free 枠 + リワード広告 |

### 1.2 技術スタック

| 領域 | 採用技術 |
| --- | --- |
| アプリ | Flutter / Dart（iOS / Android） |
| 状態管理 | Riverpod |
| ルーティング | go_router |
| 運営管理画面 | React + TypeScript + Vite（静的配信） |
| 認証 | Supabase Auth（メール OTP / TOTP MFA） |
| DB | Supabase PostgreSQL + Row Level Security |
| ストレージ | Supabase Storage |
| サーバーレス | Supabase Edge Functions（Deno / TypeScript） |
| AI | OpenAI / Gemini（Edge Functions 経由で抽象化） |
| 課金 | RevenueCat |
| 広告 | AdMob（リワード広告） |
| Push | FCM / APNs |
| Ops 前段認証 | Cloudflare Access（予定） |

### 1.3 コード規模（実測）

| 対象 | 規模 |
| --- | --- |
| Dart ファイル | 345 ファイル / 69,247 行 |
| Flutter テスト | 124 ファイル / 1,639 ケース |
| Migration | 39 ファイル / 17,733 行 |
| public テーブル | 79 テーブル + 1 View |
| RLS ポリシー | 94 本 |
| PostgreSQL 関数 | 231 本（うち `security definer` 223 本） |
| Edge Function | 48 本 |
| Ops Web ソース | 91 ファイル / テスト 537 ケース |

---

## 2. スコープと禁止事項

### 2.1 v1 で実装するもの

- 服・靴・バッグ・小物の登録（写真・金額・天候タグ）
- 地域設定 / 天気・気温連動コーデ
- AI コーデ提案（**登録済みアイテムのみ**）
- 着用記録 / 購入金額管理 / 1 回あたり着用コスト表示
- 購入予定メモ / 買い物前チェック / 簡易クローゼット診断
- SNS 共有カード（画像保存・OS 共有）
- Free 制限 / Premium 誘導 / AI クレジット管理

### 2.2 v1 で絶対に実装しないもの

これらは **設計上の禁止事項**であり、`lib/config/feature_flags.dart` で
`false` 固定されている。誤って有効化しないこと。

| フラグ | 禁止内容 |
| --- | --- |
| `ecIntegration` | EC 連携 |
| `webView` | WebView / アプリ内ブラウザ |
| `externalShopLink` | 外部販売サイトリンク（Amazon・楽天・Yahoo!・ZOZO 等） |
| `affiliate` | 購入 / 買取アフィリエイト |
| `fleaMarketPost` | フリマ投稿・出品文生成 |
| `sellingCard` | 販売用カード生成 |
| `inAppSns` | アプリ内 SNS / ユーザー間売買 |
| `stylistConsult` | スタイリスト相談 |
| `faceDiagnosis` | 顔写真診断 |
| `personalColor` | パーソナルカラー診断 |
| `virtualTryOn` | バーチャル試着 |
| `highQualityAiImage` | 高品質 AI 画像生成 |

### 2.3 一時的に無効化しているもの

| フラグ | 状態 | 理由 |
| --- | --- | --- |
| `diagnosis` | `false` | 診断 3 種・金額分析を一般ユーザー向けに一時非表示（UI-7D）。入口・ルート・BottomNav を閉じる。**内部 Service / Model / DB は温存**し、既定値を `true` に戻すだけで再表示できる状態を保つ |
| `aiAutoTagging` | `false` | 画像からの AI タグ付けは配置のみ |
| `realRevenueCat` | `false` | 課金は v1 ではスタブ |
| `realAdMob` | `false` | 広告は v1 ではモック |

### 2.4 必ず守る技術ルール

1. **AI API キーを Flutter アプリに置かない。** AI 呼び出しは必ず Edge Functions 側で行う
2. **Supabase RLS を必須にする。** 全ユーザー系テーブルで有効化し `auth.uid() = user_id` で分離
3. **WebView を実装しない。** 外部サイト遷移は OS の共有シートのみ
4. **EC 連携を実装しない。** 商品リンク・購入導線を一切作らない
5. **顔写真診断を実装しない。** 画像は服・小物の記録用途のみ。EXIF 位置情報は削除前提
6. **AI コーデ提案には登録済みの服だけを使う。** 出力 JSON を検証し、登録外 `item_id` は除外してから表示
7. AI 出力で「似合わない」「太って見える」等、体型・容姿を否定する表現を禁止
8. `service_role` / API Secret を Flutter や Ops Web へ置かない
9. Browser から Supabase Auth Admin API を直接呼ばない
10. AAL2 / RBAC / RLS / Audit をサーバー側で強制する

---

## 3. システム全体構成

```text
┌─────────────────┐         ┌──────────────────┐
│  Flutter App    │         │   Ops Web        │
│  (iOS/Android)  │         │  React + TS      │
│                 │         │  静的配信のみ     │
│  利用者向け      │         │  運営者向け       │
└────────┬────────┘         └────────┬─────────┘
         │ anon key                  │ anon key
         │ + user JWT                │ + admin JWT (AAL2)
         │                           │
         │     ┌─────────────────────┘
         │     │                 ※ Cloudflare Access が前段（予定）
         ▼     ▼
┌──────────────────────────────────────────────┐
│              Supabase                        │
│                                              │
│  Auth ── メール OTP / TOTP MFA (AAL2)         │
│                                              │
│  PostgreSQL                                  │
│    79 tables / 94 RLS policies               │
│    231 functions (223 security definer)      │
│                                              │
│  Storage                                     │
│    wardrobe-images (private)                 │
│    share-cards     (private)                 │
│    avatars         (public)                  │
│                                              │
│  Edge Functions × 48                         │
│    verify_jwt ON  : 35                       │
│    verify_jwt OFF : 13                       │
│    └─ Edge Secrets（AI キー等の正本）          │
└───────────────┬──────────────────────────────┘
                │ Edge Functions からのみ
                ▼
┌──────────────────────────────────────────────┐
│  外部プロバイダ                                │
│  OpenAI / Gemini   … AI                      │
│  RevenueCat        … 課金                     │
│  FCM / APNs        … Push                    │
│  AdMob             … リワード広告              │
│  SMTP              … メール                   │
└──────────────────────────────────────────────┘
```

### 3.1 境界の原則

| 境界 | 原則 |
| --- | --- |
| Flutter → 外部 API | **直接呼ばない。** 必ず Edge Functions 経由 |
| Ops Web → Auth Admin API | **Browser から直接呼ばない。** Edge Functions 経由 |
| Flutter / Ops → Secret | **保持しない。** Edge Secrets が正本 |
| Edge → DB | `service_role` を使う場合も RPC 経由で権限を絞る |
| 管理機能 | Flutter アプリ内には持たない（OPS-MIGRATE-ADMIN で撤去済み） |

### 3.2 管理機能の一本化

Phase OPS-MIGRATE-ADMIN で、Flutter アプリ内の管理画面・管理者メニュー・
管理者 Route を撤去し、管理機能は Ops Web へ一本化した。
管理操作は **Cloudflare Access + Supabase Auth + TOTP AAL2 + RBAC** で
保護された Ops Web からのみ行う。

> ルート表に残る `/settings/admin` 系は撤去過程の互換経路で、
> 一般利用者には露出しない。

---

## 4. Flutter アプリ設計

### 4.1 レイヤ構成

```text
lib/
  main.dart / app.dart          エントリポイント
  config/                       環境変数・機能フラグ
    env.dart                    SUPABASE_URL 等（未設定ならモックモード）
    feature_flags.dart          v1 禁止事項の無効化
    legal_config.dart           規約・プライバシー
    store_links.dart            ストアリンク
  core/
    constants/                  プラン・カテゴリ・天気の定数
    theme/                      ColorTokens / DesignTokens / テーマ構築
    router/                     app_router.dart / route_names.dart
    utils/ errors/ providers.dart
  data/
    models/                     データモデル
    repositories/               リポジトリ（抽象）
    datasources/
      supabase/                 実接続
      mock/                     モックモード用
      faq/ release/ status/ support/
  domain/services/              ビジネスロジック
  features/                     画面（各 screens/ と widgets/）
  shared/
    widgets/                    共通 UI 部品
    data/                       マスタ（カテゴリ taxonomy・市区町村）
```

### 4.2 機能モジュール（`lib/features/`）

| モジュール | 役割 |
| --- | --- |
| `auth` | メール OTP 認証 |
| `onboarding` | 初回設定（性別・スタイル・利用目的・地域） |
| `home` | ホーム（天気カード・今日のコーデ） |
| `closet` | クローゼット一覧・アイテム詳細 |
| `item_form` | アイテム登録・編集 |
| `outfits` | コーデ一覧・詳細 |
| `ai_outfit` | AI コーデ提案 |
| `wear_log` | 着用記録 |
| `diagnosis` | クローゼット診断・金額分析（現在フラグで非表示） |
| `purchase_memo` | 購入予定メモ・買い物前チェック |
| `share_card` | SNS 共有カード生成 |
| `billing` | Paywall / Premium |
| `ads` | リワード広告 |
| `faq` | FAQ（オフライン同梱 + サーバー Snapshot） |
| `support` | 問い合わせチケット |
| `status` | サービス稼働状況 |
| `release` | 必須更新 / What's New |
| `legal` | 規約・プライバシー・同意 |
| `settings` | 各種設定 |

### 4.3 主要ルート

```text
/                      スプラッシュ
/auth                  認証
/onboarding            初回設定
/consent               同意
/home                  ホーム
/closet                クローゼット
/item-form             アイテム登録・編集
/item-detail           アイテム詳細
/outfits               コーデ一覧
/outfit-detail         コーデ詳細
/ai-outfit             AI コーデ提案
/records /wear-log     着用記録
/diagnosis             診断（フラグで非表示）
/diagnosis-result      診断結果
/purchase-memo         購入予定メモ
/purchase-memo-form    購入予定メモ編集
/paywall               Premium 誘導
/premium-success       購入完了
/faq /faq/detail       FAQ
/support/tickets       問い合わせ一覧
/support/tickets/new   問い合わせ作成
/support/ticket-detail 問い合わせ詳細
/contact               連絡先
/service-status        稼働状況
/required-update       必須更新
/whats-new             更新内容
/legal                 規約
/settings              設定
/settings/profile      プロフィール
/settings/notifications 通知設定
/settings/ai-data-usage AI データ利用
```

### 4.4 ドメインサービス（`lib/domain/services/`）

| サービス | 責務 |
| --- | --- |
| `ai_outfit_service` | AI コーデ提案のオーケストレーション |
| `ai_output_validator` | **AI 出力の検証（Flutter 側の二重化）** |
| `ai_credit_service` | AI クレジットの消費 / 返却 |
| `credit_service` | クレジット残高 |
| `billing_limit_service` | プラン別の機能ゲーティング |
| `usage_limit_service` | 件数・容量上限 |
| `reward_unlock_service` | リワード広告による解放 |
| `weather_service` | 天気取得・気温帯判定 |
| `closet_diagnosis_service` | クローゼット診断 |
| `cost_analysis_service` | 1 回あたり着用コスト算出 |
| `share_card_render_service` | 共有カード描画 |
| `analytics_service` | 計測 |
| `auth_controller` | 認証状態 |
| `faq_service` | FAQ |
| `ads/` `push/` `revenuecat/` | 各外部連携のラッパ |

### 4.5 モックモード

`SUPABASE_URL` 未設定時はモックモードで起動し、
`lib/data/datasources/mock/mock_data.dart` のデータで
Home / Closet / AI コーデ等を表示できる。ローカルでの UI 確認に使う。

---

## 5. データベース設計

### 5.1 テーブル群（79 テーブル）

Migration 単位でグルーピングすると、設計の層がそのまま現れる。

#### 利用者アプリの中核（0001）

```text
users                   ユーザー（プラン・オンボーディング状態・地域設定）
user_locations          地域（都道府県・市区町村・緯度経度・タイムゾーン）
wardrobe_items          手持ちアイテム（写真・金額・カテゴリ・天候タグ）
outfits / outfit_items  コーデとその構成アイテム
wear_logs / wear_log_items  着用記録
purchase_memos          購入予定メモ
purchase_check_results  買い物前チェック結果
share_cards             共有カード
ai_suggestions          AI 提案履歴
subscriptions           契約
user_credit_balances    AI クレジット残高
credit_transactions     クレジット増減（追記）
feature_usage_logs      機能利用ログ（Free 枠判定）
analytics_events        計測イベント
ad_events               広告イベント
weather_forecasts       天気予報
```

#### 利用者アプリの拡張（0005〜0027）

```text
0005  users 地域列の追加
0007  weather_cache               天気キャッシュ
0009  storage_usage_snapshots     容量上限判定
0016  admin_users                 管理者（初期版）
0018  trend_keywords              トレンド辞書
0019  trend_update_runs           トレンド自動更新
0022  revenuecat_webhook_events   課金 Webhook 冪等性
0023  ad_reward_sessions          リワード広告セッション
      admob_ssv_transactions      AdMob SSV
0024  device_push_tokens          Push トークン
      notification_jobs           Push ジョブ
      notification_settings       通知設定
0025  admin_test_notification_logs  管理者テスト送信
0026  notification_broadcasts     一斉配信
0027  user_consents               同意記録
```

#### 運営管理基盤（0028〜0038）

```text
0028  admin_permissions / admin_role_permissions / admin_audit_logs
        RBAC カタログと監査（OPS-1）
0031  faq_categories / faq_articles / faq_article_versions
      faq_publication_snapshots / faq_feedback
        FAQ CMS（OPS-2）
0032  support_tickets / support_ticket_messages / support_ticket_events
      support_ticket_internal_notes / support_ticket_labels
      support_ticket_label_links / support_ticket_macros
      support_ticket_rate_limits
        問い合わせ Ticket（OPS-3）
0033  support_ticket_read_states / support_ticket_notification_outbox
        未読管理・返信 Push Outbox（OPS-3.1）
0034  service_incidents / incident_components / incident_updates
      incident_events / service_components / public_status_snapshots
        障害・稼働状況・メンテナンス（OPS-4）
0035  billing_customer_refs / billing_reconciliation_runs
      billing_refund_requests / billing_refund_events
        課金運用・不整合検知・返金申請（OPS-5）
0036  ai_model_catalog / ai_feature_routes / ai_route_versions
      ai_provider_request_logs / ai_health_checks
      ai_daily_usage_aggregates
        AI Gateway（OPS-6）
0037  app_releases / app_release_versions / release_checklist_templates
      release_checklist_items / release_approvals
      app_update_policies / app_update_policy_versions
      public_release_snapshots
        リリース管理（OPS-7）
0038  admin_invitations / admin_change_requests / admin_security_events
      admin_access_reviews / admin_access_review_items
        管理者アクセス管理（OPS-8）
0039  （テーブル追加なし）public table 権限 Hardening
```

### 5.2 Storage バケット

| バケット | 公開 | 用途 |
| --- | --- | --- |
| `wardrobe-images` | private | アイテム写真 |
| `share-cards` | private | 共有カード画像 |
| `avatars` | **public** | アバター |

いずれも `(storage.foldername(name))[1] = auth.uid()::text` で
ユーザーごとにフォルダ分離する RLS を持つ。

### 5.3 Migration 運用ルール

- `supabase/migrations/` に**連番で追加**し、**冪等に書く**
- **`0001〜0038` は Freeze 済み。1 文字も変更しない**
- 修正が必要な場合は `0039` 以降の **Correction Migration** で行う
- Remote Dashboard の SQL Editor で手作業 DDL を追加しない
  （適用順が崩れ、`supabase_migrations.schema_migrations` にも記録されない）
- Migration 失敗を `migration repair` で履歴だけ合わせない

> **適用順の依存に注意。** 例えば `revenuecat_webhook_events` は `0022` が
> `create` し、`0035` は `alter` するだけ。`0022` を飛ばして `0035` を流すと
> `42P01 relation does not exist` になる。必ず `supabase db push` で
> 連番どおりに適用する。

---

## 6. セキュリティ設計（RLS / 権限）

### 6.1 多層防御

```text
Layer 1  Cloudflare Access        Ops Web の前段認証（予定）
Layer 2  Supabase Auth            メール OTP / TOTP MFA
Layer 3  AAL2 強制                管理操作は aal2 のみ
Layer 4  RBAC                     Role × permission_key
Layer 5  GRANT                    Role への Table / Function 権限
Layer 6  RLS                      行レベルの分離
Layer 7  Audit                    admin_audit_logs / admin_security_events
```

### 6.2 Supabase Role と権限（0039 適用後の実測値）

| Role | SELECT | INSERT | UPDATE | DELETE | TRUNCATE | REFERENCES | TRIGGER |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `anon` | 33 | 33 | 33 | 33 | **0** | **0** | **0** |
| `authenticated` | 72 | 33 | 33 | 33 | **0** | **0** | **0** |
| `service_role` | 80 | 80 | 80 | 80 | 80 | 80 | 80 |

- **RLS は public の 79 テーブル全件で有効**
- 管理 / Ops テーブル 46 件は `anon` の権限 **0**、`authenticated` は **読み取りのみ**
- `service_role` 専用 RPC は `authenticated` から実行不可

#### Default Privileges の Hardening（Migration 0039）

Supabase 既定の Default Privileges
（`alter default privileges in schema public grant all on tables to
postgres, anon, authenticated, service_role`）により、`0001〜0030` 生成の
legacy テーブルには `anon` / `authenticated` へ `ALL`（= TRUNCATE /
REFERENCES / TRIGGER を含む）が付いていた。

`0039` で以下を行った。

1. 既存テーブルから `TRUNCATE / REFERENCES / TRIGGER` を revoke
2. Default ACL を補正し、**将来の新規テーブルで再発させない**

補正先の Role は決め打ちせず、実行時に `pg_default_acl` × `pg_class` を読み、
「実際に public の Table を所有していて、かつ `anon` / `authenticated` へ
D/x/t を配っている Role」にだけ発行する。実測では `postgres` の 1 件。
`public` にテーブルを作らない `supabase_admin` の Default ACL には触れない。

`SELECT / INSERT / UPDATE / DELETE` と `service_role` の権限は一切変更していない。

### 6.3 RBAC（管理者ロールと権限）

#### Role（5 種）

| Role | 位置づけ |
| --- | --- |
| `owner` | 全権限。**最後の Active Owner は無効化・降格不可** |
| `operations_admin` | 運用管理 |
| `support` | 問い合わせ対応 |
| `billing` | 課金・返金 |
| `readonly` | 参照のみ |

#### permission_key（18 種）

```text
dashboard.read          ダッシュボード
system.read             システム情報
audit.read              監査ログ
faq.read / faq.write    FAQ CMS
ticket.read / ticket.reply   問い合わせ
notification.read / notification.preview / notification.send   Push
incident.read / incident.write   障害・稼働状況
billing.read            課金参照
refund.approve          返金承認
ai.read                 AI Gateway 参照
release.read / release.write   リリース管理
admin.manage            管理者管理
```

- Permission Matrix は **読み取り専用**。Browser から Role Permission を編集する機能を作らない
- 判定は `auth.uid()` / `auth.jwt()` から行い、`has_admin_permission` が
  `auth.jwt() ->> 'aal'` を見て AAL2 を強制する
- **AAL1 の管理者は permissions = `[]`**（権限ゼロ）

### 6.4 管理者アクセス管理の不変条件（OPS-8）

| 条件 | 挙動 |
| --- | --- |
| 最後の Active Owner の無効化 / 降格 | `OPS_ADMIN_LAST_OWNER_PROTECTED` |
| 自分自身の無効化 / Role 変更 | `OPS_ADMIN_SELF_CHANGE_FORBIDDEN` |
| 申請者本人による承認 | `OPS_ADMIN_SELF_APPROVAL_FORBIDDEN` |
| 招待で `owner` を指定 | `OPS_ADMIN_INVALID_ROLE` |
| 招待の再送 | 5 回まで。6 回目以降 / 15 分以内は `OPS_ADMIN_INVITE_RATE_LIMITED` |
| 無効化 → Auth Ban 失敗 | `is_active` は false のまま / `auth_ban_state = ban_failed` / **Auth User は残存** |
| 承認なしの再有効化 | 拒否 |
| 楽観ロック | version 不一致で `OPS_ADMIN_VERSION_CONFLICT`（sqlstate 40001） |

- 無効化は `admin_users.is_active = false` を**先に確定**する
- Auth Ban が失敗しても Active へ戻さない
- Auth User は削除しない
- MFA Factor は **Auth Admin API 経由**で削除する（`auth.mfa_factors` を直接 DELETE しない）
- Owner 昇格 / 降格 / 再有効化 / MFA 復旧は**別管理者による二者承認**

### 6.5 秘密情報の扱い

保存・ログ出力してはいけないもの。

```text
service_role key / anon key 実値 / JWT / Access Token
DB Password / Connection String
Provider Secret（Gemini / RevenueCat / FCM / APNs / AdMob / SMTP）
MFA Secret / factorId metadata
Full Email（Masked Email のみ扱う）
Admin invite token
```

- 監査ログはメール・`email` / `factorId` metadata をすべて拒否する
- 危険な列名（`api_key` / `jwt` / `mfa_secret` / `factor_id` / `receipt` /
  `password` 等）は **0 件**（`*_hash` / `*_masked` は除外して判定）
- Firebase の Client API Key はクライアント公開前提であり、Secret と混同しない

---

## 7. Edge Functions 設計

### 7.1 概要

48 本。`supabase/config.toml` が正本で、48 本すべてを明示宣言している。
宣言漏れがあると Deploy 対象から外れて気付けないため、
`ops/tests/edgeFunctionConfig.test.ts` がテストで落とす。

| 区分 | 件数 |
| --- | --- |
| `verify_jwt = true` | **35** |
| `verify_jwt = false` | **13** |

### 7.2 verify_jwt OFF の 13 本と保護方式

`verify_jwt` を OFF にできるのは次の 3 類型のみ。利用者認証が必要な
Function を OFF にしてはいけない。

| 類型 | Function | 保護方式 |
| --- | --- | --- |
| Provider 署名検証 | `admob-reward-ssv` | AdMob SSV 署名 |
| | `revenuecat-webhook` | RevenueCat 署名 |
| 公開読み取り専用 | `get-public-faq-snapshot` | 公開 Snapshot のみ返す |
| | `get-public-release-policy` | 同上 |
| | `get-public-service-status` | 同上（`internal` を含まない） |
| | `log-event` | 書き込み専用・内容を返さない |
| 専用 Cron Token | `enqueue-notification-jobs` | Cron Token |
| | `send-notification-jobs` | Cron Token |
| | `process-support-ticket-notifications` | `SUPPORT_NOTIFICATION_CRON_TOKEN` |
| | `process-scheduled-incidents` | `INCIDENT_CRON_TOKEN` |
| | `publish-scheduled-faq` | `FAQ_CRON_TOKEN` |
| | `maintain-ai-ops-data` | `AI_OPS_CRON_TOKEN` |
| | `update-trend-dictionary` | `TREND_UPDATE_ADMIN_TOKEN` |

Cron / Admin Token は **未設定なら Fail-closed**（401 または 500）。
Secret が無い状態で成功させない。

### 7.3 verify_jwt ON の 35 本（機能別）

```text
利用者向け
  ai-outfit                  AI コーデ提案
  ai-diagnosis               クローゼット診断
  ai-shopping-check          買い物前チェック
  ai-image-tagging           画像タグ付け
  get-weather                天気取得
  share-card-text            共有カード文言
  consume-ai-credit          クレジット消費
  refund-ai-credit           クレジット返却
  create-ad-reward-session   リワード広告セッション
  grant-reward-credit        リワード付与
  register-push-token        Push トークン登録
  unregister-push-token      Push トークン解除
  sync-revenuecat-subscription  課金同期
  delete-account             退会

問い合わせ
  create-support-ticket           作成
  post-support-ticket-message     投稿
  get-support-ticket-thread       スレッド取得
  list-my-support-tickets         一覧
  get-support-unread-summary      未読サマリ
  mark-support-ticket-read        既読化
  submit-ticket-close             クローズ
  submit-faq-feedback             FAQ フィードバック

運営向け
  admin-dashboard-summary                 ダッシュボード
  ai-provider-health                      AI ヘルスチェック
  ops-reconcile-revenuecat-subscription   課金再同期
  enqueue-admin-broadcast-notification    一斉配信登録
  cancel-admin-broadcast-notification     一斉配信取消
  send-admin-test-notification            テスト送信

管理者管理
  invite-ops-admin / resend-ops-admin-invite / cancel-ops-admin-invite
  disable-ops-admin / reactivate-ops-admin
  request-ops-admin-mfa-reset / execute-ops-admin-mfa-reset
```

### 7.4 Flutter から直接呼ぶ Function

Flutter が `functions.invoke()` するのは次の 9 本のみ。

```text
ai-outfit / consume-ai-credit / refund-ai-credit
grant-reward-credit / register-push-token / unregister-push-token
share-card-text / log-event / delete-account
```

その他はサーバー側 / Ops 側から呼ぶ。

---

## 8. AI 設計

### 8.1 AI コーデ提案のフロー

```text
1. requestId を 1 回だけ生成（クライアント一意 / UUID v4）
2. Kill Switch / disabled 判定   ← Credit 消費・画像送信より前
3. consume-ai-credit  （request_id で冪等）
4. ai-outfit 実行
     Edge Secrets から API キーを取得
     Primary → 失敗なら Fallback（最大 1 回・合計 2 Attempt）
5. サーバー側で出力 JSON を検証
6. 失敗なら refund-ai-credit（同一 request_id は二重返却しない）
7. Flutter 側でも AiOutputValidator が再検証
```

### 8.2 AI 出力の検証（二重化）

CLAUDE.md §6 / §7 に対応する設計。サーバーと Flutter の両方で検証する。

- **登録外 `item_id` を除外**してから表示する
- 禁止ワードを含む出力を弾く
  - EC / 販売系: `amazon` `楽天` `yahoo` `zozo` `メルカリ` `ラクマ` `出品`
  - 購入煽り: `購入はこちら` `買いましょう` `絶対買うべき` `買うべき`
  - 体型・容姿否定: `似合いません` `似合わない` `太って見える` `老けて見える` `顔色が悪い`

### 8.3 AI Gateway（OPS-6 / Migration 0036）

Feature 別に Runtime Config を持ち、Ops から制御する。

| Feature Key | 対応 Function |
| --- | --- |
| `ai_outfit` | `ai-outfit` |
| `image_tagging` | `ai-image-tagging` |
| `trend_dictionary_update` | `update-trend-dictionary` |

`ai-provider-health` は状態確認のみで Feature ではない。

#### 設計上の不変条件（0036 ヘッダに明記）

1. **API Key は Supabase Edge Secrets が正本。DB へ保存しない**
2. Ops から Secret を編集できない。任意 Endpoint も持たせない
3. Provider 名・Model 名・内部 Error を Flutter へ出さない
4. Prompt / 画像 / base64 / AI 出力 / User ID / Item ID を
   運用ログへ保存しない（**列そのものを作らない**）
5. `disabled` 判定は Credit 消費・画像送信より前
6. Fallback は最大 1 回（Primary と合わせて最大 2 Attempt）
7. 未検証 Model を `active` 扱いしない
8. 価格を推測して Seed しない
9. Kill Switch は AI だけを止める（アプリ全体を止めない）
10. Incident / Push を自動作成・自動送信しない

#### 運用できる項目

```text
enabled / mock / disabled 切替
Primary / Fallback Model
Kill Switch
Health / Smoke Test
Route Version（不変履歴）と Rollback
Metrics / Token / 推定 Cost
```

---

## 9. 課金・クレジット・制限設計

### 9.1 プラン

| プラン | 値 |
| --- | --- |
| Free | `free` |
| Premium | `premium` |

`users.plan_source` で plan の出所を区別する（`revenuecat` / `admin` / `promo`）。
`admin` / `promo` は RevenueCat 同期で上書きしない運用にできる。

### 9.2 件数・容量上限（`UsageLimits`）

| 項目 | Free | Premium |
| --- | --- | --- |
| 登録アイテム数 | 30 | 1,000 |
| ストレージ | 300 MB | 5 GB |
| 購入予定メモ | 20 | 200 |

### 9.3 回数制限（`PlanLimits`）

| 機能 | Free | Premium |
| --- | --- | --- |
| AI コーデ提案 | 1 回 / 日 | 10 回 / 日 |
| リワード広告での追加 | 3 回 / 日 | — |
| 簡易診断 | 1 回 / 月 | 実質無制限 |
| 買い物前チェック | 1 回 / 月 | 実質無制限 |
| SNS 共有カード | 3 回 / 月 | 実質無制限 |

クライアント側のゲーティング値はサーバーと同値。判定の正本はサーバー。

### 9.4 AI クレジット

- `user_credit_balances` が残高、`credit_transactions` が追記台帳
- 消費・返却は `request_id` による **サーバー idempotency** で二重処理を防ぐ
- 残高不足は `InsufficientCreditError`
- AI 生成失敗時は `reason = 'ai_generation_failed'` で返却

### 9.5 RevenueCat 連携（OPS-5 / Migration 0022・0035）

```text
revenuecat_webhook_events    Webhook 冪等性（本文全文は保存しない・最小監査）
billing_customer_refs        顧客参照
billing_reconciliation_runs  不整合検知の実行
billing_refund_requests      返金申請
billing_refund_events        返金イベント
```

Webhook の状態遷移（0035 で拡張）。

```text
旧: received / processed / failed
新: received / processing / retry / processed / failed_terminal
```

**重要な修正**: 失敗した RevenueCat Webhook が同じ `event_id` で再送された場合でも
`retry` 状態なら再処理できるようにしてある。

- raw body / Receipt / 注文 ID を保存する列は作らない
- Ops の返金承認は**ストア返金の実行ではない**。返金の自動実行は実装しない

### 9.6 リワード広告（Migration 0023）

```text
ad_reward_sessions       セッション
admob_ssv_transactions   AdMob Server-Side Verification
```

`create-ad-reward-session` → 広告視聴 → `admob-reward-ssv`（署名検証）→
`grant-reward-credit` の順で、クライアントの自己申告では付与しない。

---

## 10. 天気連動設計

### 10.1 データ

```text
weather_forecasts   予報
weather_cache       キャッシュ（0007）
user_locations      地域（都道府県・市区町村・緯度経度・タイムゾーン）
```

- 既定タイムゾーンは `Asia/Tokyo`、既定国は `Japan`
- 都道府県ごとの緯度経度マスタを `weather_constants.dart` に持つ
- 現在地利用は `users.use_current_location` でユーザーが選択

### 10.2 天候タグ

アイテムに付与し、AI コーデの適合判定に使う。

```text
防水 / 防寒 / 通気 / UV対策 / 旅行向き / 通勤向き
```

降水確率のしきい値は `rainThreshold = 50`（%）。

### 10.3 AI コーデへの反映

気温帯・天候からコーデルールを決め、AI 出力に対して
**天気適合・カテゴリ重複チェック**をかける。
詳細ルールは `.claude/skills/weather-outfit-rules` を参照。

---

## 11. Ops Web（運営管理画面）設計

### 11.1 位置づけ

利用者向け Flutter アプリとは**別の配信物**。
**サーバーを持たない静的配信**であり、`service_role` key を一切保持しない。

### 11.2 画面構成

| 領域 | ルート |
| --- | --- |
| 認証 | `/login` `/mfa` `/unauthorized` |
| ダッシュボード | `/` `/dashboard` |
| システム | `/system` |
| 監査 | `/audit` |
| FAQ CMS | `/faq` `/faq/new` `/faq/categories` `/faq/feedback` |
| 問い合わせ | `/tickets` `/tickets/macros` |
| 通知 | `/notifications` `/notifications/new` |
| 障害・稼働状況 | `/incidents` `/incidents/new` `/incidents/components` |
| 課金 | `/billing` `/billing/refunds` `/billing/webhooks` |
| AI Gateway | `/ai` `/ai/models` `/ai/health` `/ai/history` |
| リリース管理 | `/releases` `/releases/new` `/releases/policies` `/releases/policies/new` |
| 管理者管理 | `/settings` `/settings/admins` `/settings/admins/invitations` `/settings/permissions` `/settings/security` `/settings/access-reviews` |

### 11.3 Phase 別の実装内容

| Phase | 内容 |
| --- | --- |
| OPS-0 / OPS-1 | Ops 基盤、認証、MFA、AAL2、RBAC、Audit、System Dashboard |
| OPS-NOTIFY | Web 管理型 Push 通知センター（dryRun / 自分へのテスト送信 / 配信 / 予約 / 取消 / 履歴） |
| OPS-MIGRATE-ADMIN | Flutter 内の旧管理画面を削除し、管理を Ops Web へ統一 |
| OPS-2 | FAQ CMS + Flutter オフライン FAQ |
| OPS-3 | 問い合わせ Ticket（認証済み / Guest / 会話 / 内部メモ / 担当 / Priority / Label / Macro / SLA） |
| OPS-3.1 | 未読管理・返信 Push Outbox（Retry / 未読 Badge / Push キュー状態表示） |
| OPS-4 | Incident / Status / Maintenance / App Banner |
| OPS-5 | RevenueCat 課金運用・不整合検知・再同期・返金申請 |
| OPS-6 | AI Gateway |
| OPS-7 | Release 管理 |
| OPS-8 | 管理者アクセス管理 |
| OPS-HARDEN-1 | 全自動テストの初回全実行・Migration Fresh 適用・CI 追加 |
| OPS-HARDEN-2 | DB 権限 Hardening（0039）・CI 実走 |

### 11.4 Ops の設計制約

- Secret を持たない（`VITE_SUPABASE_*` が無ければモック表示で `build` が通る）
- Browser から Auth Admin API を呼ばない
- 取得失敗時に「0」を表示しない（モックの数字を出さない）
- Permission Matrix は読み取り専用・書き込み RPC 0 件
- 公開 Status Snapshot に `internal` を含めない

---

## 12. 通知設計

### 12.1 データ

```text
device_push_tokens              端末トークン
notification_settings           ユーザー通知設定
notification_jobs               配信ジョブ
notification_broadcasts         一斉配信
admin_test_notification_logs    管理者テスト送信
support_ticket_notification_outbox  問い合わせ返信 Outbox
support_ticket_read_states      未読状態
```

### 12.2 配信パイプライン

```text
enqueue-notification-jobs（Cron Token）
  → notification_jobs へ登録
  → send-notification-jobs（Cron Token）
  → FCM / APNs
```

問い合わせ返信は Outbox パターンで、
`process-support-ticket-notifications` が claim → 送信 → complete する。
失敗時は backoff 付き Retry。

### 12.3 制約

- 障害情報から Push を自動送信しない
- 一斉配信は dryRun → 自分へのテスト送信 → 二段階確認を必ず経由する
- Guest へのメール通知は未実装

---

## 13. リリース管理設計

### 13.1 データ（Migration 0037）

```text
app_releases                  Android / iOS Release 台帳
app_release_versions          追記専用の編集履歴
release_checklist_templates   Checklist テンプレート
release_checklist_items       Checklist 実体
release_approvals             承認
app_update_policies           更新ポリシー
app_update_policy_versions    追記専用履歴
public_release_snapshots      公開 Snapshot
```

### 13.2 設計上の不変条件（0037 ヘッダに明記）

1. **Ops の Release 状態は実ストアの状態ではない**
2. App Store Connect / Google Play / Codemagic の API は使わない
3. 証明書 / 署名鍵 / Provisioning Profile / Store Credential を保存しない
4. 任意 URL を保存しない。Store URL も保存しない
5. Release 作成者と必須更新 Policy 作成者の**自己承認を禁止**
6. required 更新にはストア公開確認・別管理者承認が必要
7. **Version 判定は Build Number（整数）で行う**
8. Public Snapshot に Internal 情報・Admin ID・Commit を含めない

### 13.3 更新ポリシー

| 種別 | 挙動 |
| --- | --- |
| recommended update | 推奨更新の案内 |
| required update | `/required-update` で利用を止める |
| Grace | 猶予期間 |
| Fail-open | ポリシー取得失敗時はアプリを止めない |

`/whats-new` で更新内容を表示する。

---

## 14. 品質保証・CI 設計

### 14.1 品質ベースライン（OPS-HARDEN-2 時点の実測）

| 項目 | 状態 |
| --- | --- |
| `dart format --output=none --set-exit-if-changed .` | 成功（差分なし・345 ファイル） |
| `flutter analyze` | 成功（No issues found!） |
| `flutter test` | **1,639 / 1,639 成功**（skip 0 / fail 0） |
| Ops `npm ci` / `typecheck` / `lint` / `build` | 成功 |
| Ops `npm test` | **537 / 537 成功**（skip 0 / fail 0・18 ファイル） |
| Edge Function `deno check` | **48 / 48 成功** |
| Migration Fresh 適用 | **0001〜0039 の 39 / 39 成功** |
| `supabase db lint` | error **0** |
| Secret 実値の混入 | **0 件** |
| GitHub Actions | **3 Job green** |

**この水準を下回る変更を main へ入れない。**

### 14.2 GitHub Actions（`.github/workflows/quality-gates.yml`）

```yaml
on:
  push:
    branches: ['**']
  pull_request:
  workflow_dispatch:

permissions:
  contents: read
```

| Job | 内容 |
| --- | --- |
| Flutter | `pub get` / `dart format` / `analyze` / `test`（Flutter 3.44.8 固定） |
| Ops Web | `npm ci` / `typecheck` / `lint` / `test` / `build`（Node 22 固定） |
| Edge Functions | 全 48 Function の `deno check` |

CI セキュリティ要件。

```text
secrets 参照      0 件
permissions       contents: read のみ
deployment job    なし
artifact upload   なし
production 接続   なし
continue-on-error 禁止
```

### 14.3 ローカル DB 検証ハーネス

`supabase/tests/local_harness/` — Docker が使えない環境でも
`0001〜0039` を Fresh 適用して権限を実測できる。**本番 / Staging へは接続しない。**

```bash
supabase/tests/local_harness/run_db_checks.sh
```

| ファイル | 役割 |
| --- | --- |
| `00_supabase_bootstrap.sql` | Supabase 相当の Role / Schema / Default Privileges |
| `01_auth_storage_stub.sql` | `auth` / `storage` の最小 stub |
| `reset_local_db.sh` | クラスタ作成 + Migration 連番適用 |
| `privilege_regression_test.sql` | 権限回帰テスト |
| `run_db_checks.sh` | 上記を一括実行 |

権限回帰テストは Catalog を読むだけでなく**実際に `set role` して実行**し、
わざと権限を戻すと落ちること（negative control）も確認済み。

### 14.4 テスト設計の方針

- テストの削除・skip・期待値の緩和で通さない
- 文字列検索だけで成功判定しない
- 「〜しない」という注釈を実装と誤認しないよう、
  コメントを除いた実コードで判定する（`stripComments` / `stripSqlComments`）
- 行折り返しで一致が外れないよう `flattenWhitespace` で判定する

---

## 15. 環境・デプロイ設計

### 15.1 環境

| 環境 | 状態 |
| --- | --- |
| Local（Docker / ローカル PostgreSQL） | 稼働 |
| CI（GitHub Actions） | 稼働・3 Job green |
| Staging Supabase | **未接続**（STAGING-1 で構築予定） |
| Production Supabase | **未接続 / 未反映** |

### 15.2 デプロイ順序

```text
1. Migration 適用（連番どおり・db push --dry-run を先に実行）
2. Edge Functions Deploy（config.toml が正本・--prune は使わない）
3. Secrets 設定（Edge Secrets が正本）
4. Cron 設定
5. 外部 Provider 接続
6. Ops Web 配信（Cloudflare Access 前段）
7. アプリ配信
```

`0038`（管理者アクセス管理）を適用したら、**Ops を触る前に
管理者系 Edge Function を Deploy する**。Deploy 前は Ops の `/settings` から
招待・無効化・MFA 復旧を実行できない。

本番未適用の Migration: `0028〜0039`。

### 15.3 Phase ロードマップ

```text
OPS-0 〜 OPS-8        完了
OPS-HARDEN-1          完了（全テスト初回実行・CI 追加）
OPS-HARDEN-2          完了（DB 権限 Hardening・CI 実走）
STAGING-1             進行中（Staging Supabase 構築・Migration 適用・Edge Deploy）
  ↓
Secrets 設定
  ↓
RevenueCat / Gemini / FCM 等を Staging 接続
  ↓
Android 実機 E2E
  ↓
iOS 実機 E2E
  ↓
Production 移行
```

### 15.4 本番公開状態

```text
コード実装         OPS-0〜OPS-8 完了
Local Quality      PASS
CI                 PASS（3 Job green）
Staging Supabase   未接続
Production Supabase 未接続 / 未反映
Edge Deploy        未実施
External Provider  未接続
Android 実機 E2E   未実施
iOS 実機 E2E       未実施
Store              未提出

本番公開: BLOCKED
```

### 15.5 Known Issues

| # | 内容 |
| --- | --- |
| 1 | legacy 33 relation への `anon` の CRUD GRANT が残存（Supabase 既定由来）。RLS 全件有効で実効漏洩 0 を実測確認済み。推測での REVOKE はしない |
| 2 | `supabase_admin` の Default ACL は `arwdDxt` のまま（public にテーブルを作らないため意図的に対象外） |
| 3 | Sequence / Function の Default ACL は現行設計のまま |
| 4 | 権限の実測値はローカル再現環境のもの。Staging / 本番適用後に再測定が必要 |

---

## 16. ドキュメント索引

### 16.1 全体・仕様

| ドキュメント | 内容 |
| --- | --- |
| `CLAUDE.md` | 開発指針・禁止事項・技術ルール |
| `README.md` | サービス概要・技術スタック |
| `docs/CLOSETTA_v1_DEV_SPEC.md` | v1 開発仕様 |
| `docs/MVP_FLOW.md` | MVP フロー |
| `docs/API_SPEC.md` | API 仕様 |
| `docs/DB_SCHEMA.md` | DB スキーマ |
| `docs/RLS_POLICY.md` | RLS ポリシー |
| `docs/EDGE_FUNCTIONS.md` | Edge Functions |
| `docs/LOCAL_SETUP.md` | ローカル環境構築 |
| `docs/SUPABASE_APPLY.md` | Supabase 適用手順 |

### 16.2 機能別

| ドキュメント | 内容 |
| --- | --- |
| `docs/ai_outfit_mvp.md` | AI コーデ |
| `docs/ai_credit_ledger.md` | AI クレジット台帳 |
| `docs/ai_image_tagging_mvp.md` | 画像タグ付け |
| `docs/ai_provider_admin.md` | AI Provider 管理 |
| `docs/trend_dictionary_mvp.md` / `trend_auto_update_mvp.md` | トレンド辞書 |
| `docs/share_card_current_map.md` | 共有カード |
| `docs/admin_dashboard.md` | 管理ダッシュボード |
| `docs/security_billing_preflight.md` | 課金セキュリティ |
| `docs/status/USER_STATUS_FLOW.md` | 稼働状況 |
| `docs/support/USER_SUPPORT_FLOW.md` | 問い合わせ |
| `docs/faq/BUNDLED_FAQ_CONTENT.md` | 同梱 FAQ |

### 16.3 Ops（運営基盤）

```text
アーキテクチャ   docs/ops/ARCHITECTURE.md
判断記録         docs/ops/ADR-001-ops-web-stack.md
                 docs/ops/ADR-002-admin-auth-rbac.md
                 docs/ops/ADR-003-admin-api-boundary.md
脅威分析         docs/ops/THREAT_MODEL.md
環境             docs/ops/ENVIRONMENTS.md
前段認証         docs/ops/CLOUDFLARE_ACCESS_SETUP.md

領域別（DATA_MODEL / OPERATION / SECURITY / TEST_PLAN の 4 点セット）
  OPS_ADMIN_*        管理者管理
  OPS_AI_GATEWAY_*   AI Gateway
  OPS_BILLING_*      課金
  OPS_FAQ_*          FAQ
  OPS_INCIDENT_*     障害・稼働状況
  OPS_NOTIFY_*       通知
  OPS_RELEASE_*      リリース
  OPS_TICKET_*       問い合わせ
  OPS_TICKET_NOTIFICATION_*  返信 Push

Runbook
  OPS_ADMIN_BOOTSTRAP_OWNER_RUNBOOK.md
  OPS_ADMIN_INVITE_RUNBOOK.md
  OPS_ADMIN_DISABLE_RUNBOOK.md
  OPS_ADMIN_MFA_RECOVERY_RUNBOOK.md
  OPS_ADMIN_ACCESS_REVIEW_RUNBOOK.md
  OPS_AI_KILL_SWITCH_RUNBOOK.md
  OPS_AI_MODEL_CHANGE_RUNBOOK.md
  OPS_REQUIRED_UPDATE_RUNBOOK.md
  OPS_REFUND_OPERATION.md
```

### 16.4 リリース・品質

| ドキュメント | 内容 |
| --- | --- |
| `docs/release/OPS_HARDENING_BASELINE.md` | 品質ベースライン |
| `docs/release/OPS_HARDENING_PRIVILEGE_REPORT.md` | DB 権限 Hardening |
| `docs/release/GITHUB_ACTIONS_QUALITY_GATE_REPORT.md` | CI 実走結果 |
| `docs/release/MIGRATION_FRESH_APPLY_REPORT.md` | Migration Fresh 適用 |
| `docs/release/AUTOMATED_TEST_REPORT.md` | 自動テスト |
| `docs/release/EDGE_FUNCTION_AUTH_MATRIX.md` | Edge 認証マトリクス |
| `docs/release/RELEASE_DEPLOYMENT_ORDER.md` | デプロイ順序 |
| `docs/release/ROLLBACK_RUNBOOK.md` | ロールバック |
| `docs/release/STORE_SUBMISSION_RUNBOOK.md` | ストア提出 |
| `docs/RELEASE_READINESS_UI9.md` | リリース可否判定 |

### 16.5 開発スキル（`.claude/skills/`）

| スキル | 内容 |
| --- | --- |
| `closetta-guardrails` | v1 禁止事項のガードレール |
| `flutter-app-dev` | Flutter 開発 |
| `supabase-migration-rls` | Migration / RLS / Storage |
| `edge-function-ai` | Edge Functions からの AI 呼び出し |
| `plan-credit-limits` | プラン制限・クレジット・課金マトリクス |
| `weather-outfit-rules` | 気温別・天候別コーデルール |
