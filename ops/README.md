# CLOSETTA Ops

CLOSETTA の運用者向け管理 Web（Phase OPS-1 / OPS-NOTIFY / OPS-MIGRATE-ADMIN）。

利用者向け Flutter アプリとは別の配信物で、Supabase の `admin_users` /
RBAC / 監査ログを扱う。**サーバーを持たない静的配信**であり、
`service_role` key を一切保持しない。

**Flutter アプリには管理者画面・管理者導線を持たない。**
Phase OPS-MIGRATE-ADMIN でアプリ内の管理画面・管理者メニュー・管理者 Route を
撤去し、管理機能はこの Ops Web へ一本化した。管理操作は
Cloudflare Access + Supabase Auth + TOTP AAL2 + RBAC で保護された
CLOSETTA Ops Web からのみ行う。

- 設計: `../docs/ops/ARCHITECTURE.md`
- 脅威分析: `../docs/ops/THREAT_MODEL.md`
- 判断記録: `../docs/ops/ADR-001` / `ADR-002` / `ADR-003`
- 本番の前段認証: `../docs/ops/CLOUDFLARE_ACCESS_SETUP.md`

---

## Package Manager

**npm を使う（`package-lock.json` をコミットする）。**

リポジトリ直下の `.gitignore` に `*.lock` があるため、`yarn.lock` /
`pnpm-lock.yaml` は追跡されない。lockfile をコミットする要件を満たせるのは
npm だけ（`ADR-001-ops-web-stack.md`）。

---

## コマンド

| 目的 | コマンド |
| --- | --- |
| install | `npm install` |
| dev | `npm run dev`（http://localhost:5173） |
| typecheck | `npm run typecheck` |
| lint | `npm run lint` |
| test | `npm test` |
| build | `npm run build` |
| preview | `npm run preview` |

---

## セットアップ

```bash
cd ops
cp .env.example .env
# VITE_SUPABASE_URL / VITE_SUPABASE_ANON_KEY を開発用 Project の値で埋める
npm install
npm run dev
```

`.env` はコミットしない。`VITE_` 接頭辞の値は **すべてブラウザへ届く**ため、
秘密情報を入れないこと。

事前に Supabase 側で `supabase/migrations/0028_ops_admin_rbac_audit.sql` を
適用し、`admin_users` に自分の行（`role` と `is_active = true`）を入れておく。
権限付与は Ops からは行えない（設計どおり）。

---

## 画面

今回実装:

| Route | 権限 | 内容 |
| --- | --- | --- |
| `/login` | - | 管理者ログイン |
| `/mfa` | - | TOTP の登録 / Challenge |
| `/dashboard` | `dashboard.read` | 実データの最低限表示 |
| `/audit` | `audit.read` | 監査ログ（閲覧のみ・ページネーション・絞り込み） |
| `/system` | `system.read` | 接続・ビルド・migration・実装状態 |
| `/faq` | `faq.read` | FAQ管理（概要・記事一覧・Snapshot再生成） |
| `/faq/new` | `faq.write` | FAQ記事の新規作成 |
| `/faq/:id` | `faq.read` | FAQ記事の編集（保存・公開は `faq.write`） |
| `/faq/:id/versions` | `faq.read` | Version履歴・差分・Rollback（`faq.write`） |
| `/faq/categories` | `faq.read` | カテゴリ管理（編集は `faq.write`） |
| `/faq/feedback` | `faq.read` | FAQ評価分析 |
| `/notifications` | `notification.read` | 通知センター（概要・配信履歴） |
| `/notifications/new` | `notification.send` | 新規配信（dryRun → テスト送信 → 確認 → 配信） |
| `/notifications/:id` | `notification.read` | 配信詳細・キャンセル（`notification.send`） |
| `/tickets` | `ticket.read` | 問い合わせ一覧（概要・絞り込み・SLA・未読・通知状態） |
| `/tickets/macros` | `ticket.macro.manage` | 返信 Macro の管理 |
| `/tickets/:id` | `ticket.read` | 問い合わせ詳細・会話・内部メモ・状態・担当・ラベル・未読・通知状態 |
| `/incidents` | `incident.read` | 障害・メンテナンス一覧（概要・絞り込み・予定超過） |
| `/incidents/new` | `incident.write` | 障害情報の新規作成 |
| `/incidents/components` | `incident.read` | 構成要素の管理（編集は `incident.write`） |
| `/incidents/:id` | `incident.read` | 詳細・時系列・公開更新・内部メモ・状態・バナー |
| `/billing` | `billing.read` | 課金概要・契約一覧・不整合検知 |
| `/billing/customers/:ref` | `billing.read` | 契約詳細・Webhook 履歴・再同期（`billing.reconcile`） |
| `/billing/webhooks` | `billing.read` | RevenueCat Webhook の受信状況 |
| `/billing/refunds` | `billing.read` | 返金申請の一覧 |
| `/billing/refunds/:id` | `billing.read` | 申請詳細・承認（`refund.approve`）・完了記録（`refund.complete`） |
| `/ai` | `ai.read` | AI Gateway 概要（Mode・24h Metrics・推定コスト・Health） |
| `/ai/features/:key` | `ai.read` | 機能詳細・Kill Switch（`ai.route.write`）・ルーティング変更・Rollback・Health（`ai.health.run`） |
| `/ai/models` | `ai.read` | Model カタログ・追加/状態変更（`ai.route.write`）・単価（`ai.cost.write`） |
| `/ai/health` | `ai.read` | Provider Health の実行履歴 |
| `/ai/history` | `ai.read` | ルーティング変更履歴 |
| `/releases` | `release.read` | リリース台帳の概要と一覧 |
| `/releases/new` | `release.write` | リリースの新規作成 |
| `/releases/:id` | `release.read` | 詳細・承認（`release.approve`）・ストア公開確認（`release.store.confirm`）・状態記録 |
| `/releases/:id/checklist` | `release.read` | チェックリスト（記録は `release.write`） |
| `/releases/policies` | `release.read` | 更新ポリシー一覧 |
| `/releases/policies/new` | `release.policy.write` | ポリシー作成 |
| `/releases/policies/:id` | `release.read` | 詳細・承認・有効化（`release.policy.write`） |
| `/settings` | `admin.read` | 管理者設定の概要 |
| `/settings/admins` | `admin.read` | 管理者一覧（Masked Email のみ） |
| `/settings/admins/invitations` | `admin.manage` | 招待の作成・再送・取消 |
| `/settings/admins/:id` | `admin.read` | 詳細・Role 変更・無効化・再有効化・MFA 復旧・二者承認（操作は `admin.manage`） |
| `/settings/access-reviews` | `admin.read` | アクセスレビュー一覧（作成は `admin.access_review`） |
| `/settings/access-reviews/:id` | `admin.read` | レビューの判断・提出・承認 |
| `/settings/permissions` | `admin.read` | Role × 権限（**読み取り専用**） |
| `/settings/security` | `admin.manage` | セキュリティ履歴 |
| `/unauthorized` | - | 権限なし |

Route は Lazy Load で分割している（メイン Bundle を肥大化させない）。
「未実装」表示だけの Route は残っていない（`FUTURE_PAGES` は空）。

> **この画面から Supabase Auth Admin API を呼びません。**
> 管理者の招待・ログイン禁止（Auth Ban）・MFA Factor の削除は、
> service_role を持つ Edge Function だけが実行します。
> `ops/src/` に `supabase.auth.admin.` は 1 箇所もありません。
> **管理者の無効化は CLOSETTA アカウントの削除ではありません。**
> **メールアドレス全文・Invite Token・JWT・MFA Secret・Factor ID は
> 保存も表示もしません。**
> **Role と権限の対応は読み取り専用です（migration で変更します）。**
> **招待メールの実送信・Auth Ban・MFA 復旧は本番未確認です。**

> **CLOSETTA Ops の Release 状態は、実際の App Store / Google Play の
> 状態そのものではありません。** App Store Connect / Google Play Developer /
> Codemagic の API は連携しておらず、自動ビルド・自動提出・自動段階配信も
> 行いません。`submitted` 以降は担当者が手動で記録した値です。
> **証明書・Private Key・Provisioning Profile・ストアの認証情報を
> Ops / DB に保存しません（入力欄も作りません）。**
> **必須更新にはストア公開確認・別管理者承認・Build Number・
> 猶予期限（Grace）が必須です。作成者本人は承認できません。**

> **AI の API Key は Supabase Edge Secrets が正本。Ops には保存も表示も
> 入力欄も無い。ルーティング変更は Secret の変更ではない。**
> **推定コストは実請求額ではない。** 単価未設定の Model は
> 「推定コストを計算できません」と表示する。
> **Kill Switch は AI 機能だけを止める。アプリ全体は停止しない。**

---

## セキュリティ上の約束

1. `service_role` key をこのプロジェクトに置かない。`VITE_` を付けない。
2. 管理者判定・権限判定を UI に依存しない。実体は
   `has_admin_permission()` と RLS。
3. 高権限操作は AAL2（TOTP MFA 済み）が必須。AAL1 では権限が空になる。
4. 監査ログは表示のみ。作成は `log_admin_audit()`（security definer）経由で、
   UPDATE / DELETE の経路が存在しない。
5. 監査ログに Token・メール全文・問い合わせ本文を送らない
   （送っても DB の `assert_no_sensitive_text()` が拒否する）。
   通知 Outbox にも返信本文・Push Token・Guest Token・メールを保存しない
   （そもそも列が無い）。
   障害情報の公開 Snapshot にも内部メモ・管理者 ID を含めない。
8. 障害情報の作成・更新から Push を自動送信しない。告知は通知センターの
   dryRun → テスト送信 → 二段階確認を必ず経由する。
9. **Ops から `users.plan` を直接変更しない。** plan を引数に取る RPC も、
   plan 変更の UI も作らない。反映は RevenueCat 再同期で行う。
10. **返金を自動実行しない。** Ops の承認はストア返金の実行ではない。
   申請者本人は自分の申請を承認・却下できない。
11. Webhook raw body・Receipt・注文 ID 全文・メール・RevenueCat Secret を
   保存・表示・ログ出力しない（列そのものが無い）。
6. エラー表示は固定文言 + 短いコードのみ。例外本文・SQL・スタックトレースを
   画面へ出さない。
7. 管理者の追加・Role 変更・無効化は Supabase 側で行う。Ops からは行わない。

これらは `tests/` の各テストで機械的に検査している。

---

## テスト

```bash
npm test
```

| ファイル | 検査内容 |
| --- | --- |
| `tests/permissions.test.ts` | Role/AAL/is_active の判定、Route Guard の遷移先 |
| `tests/adminApi.test.ts` | RPC 応答の検証、AAL1 での権限除去、UA 要約 |
| `tests/errors.test.ts` | 内部詳細を漏らさないエラー変換 |
| `tests/envSafety.test.ts` | Secret がソース・`.env.example` に無いこと |
| `tests/appMeta.test.ts` | `pubspec.yaml` / migration 番号との一致 |
| `tests/login.test.tsx` | ログイン画面、失敗時の表示 |
| `tests/routeGuard.test.tsx` | 未ログイン / 非管理者 / AAL1 / 権限なしの遷移 |
| `tests/dashboard.test.tsx` | 実データ表示、モック数値を出さないこと |
| `tests/supabaseGuardrail.test.ts` | migration 0028 の権限設定を SQL から検査 |
| `tests/faqContent.test.ts` | FAQ の Markdown 検証・差分・エラー変換 |
| `tests/ticketContent.test.ts` | 問い合わせの状態遷移・SLA・Macro 差し込み |
| `tests/ticketNotification.test.ts` | 未読・通知状態の表示、Outbox の非表示項目 |
| `tests/incidentContent.test.ts` | 障害の状態遷移・内容検証・公開文と内部メモの分離 |
| `tests/billingContent.test.ts` | 返金の状態遷移・自己承認拒否・非表示項目 |
| `tests/aiContent.test.ts` | AI の取得失敗時に 0 を出さないこと・推定コスト表記・確認入力・非表示項目 |
| `tests/releaseContent.test.ts` | リリースの状態遷移・Platform/Channel 制限・自己承認拒否・必須更新の要件・非表示項目 |
| `tests/adminContent.test.ts` | Auth Admin API 非使用・Masked Email・二者承認・最終 Owner 保護・Permission Matrix 読み取り専用・取得失敗時に 0 を出さないこと |
| `tests/edgeFunctionConfig.test.ts` | `supabase/functions/` と `supabase/config.toml` の一致、`verify_jwt` の明示、OFF 13 件の許可リスト一致 |

**Phase OPS-HARDEN-1（2026-08-06）で全件を実行し、530 / 530 成功した**
（skip 0 / fail 0・17 ファイル）。

**Phase OPS-HARDEN-2（2026-08-08）で 537 / 537 成功**
（skip 0 / fail 0・18 ファイル）。`tests/edgeFunctionConfig.test.ts` を追加し、
Edge Function ディレクトリを増やしたのに `supabase/config.toml` へ
宣言し忘れると落ちるようにした。宣言漏れの Function は Deploy 対象から
外れるため、気付けないまま本番へ出る事故を防ぐ。

DB 権限そのものの回帰テストは Ops ではなくローカル DB 側にある。

```bash
../supabase/tests/local_harness/run_db_checks.sh
```

Docker 無しでローカル PostgreSQL へ `0001〜0039` を Fresh 適用し、
`anon` / `authenticated` の TRUNCATE / REFERENCES / TRIGGER が 0 であること
などを、実際に `set role` して検証する。**本番 / Staging へは接続しない。**

```bash
npm ci
npm run typecheck
npm run lint
npm test
npm run build
```

結果は `../docs/release/AUTOMATED_TEST_REPORT.md`、
基準線は `../docs/release/OPS_HARDENING_BASELINE.md`。
push / pull_request では `.github/workflows/quality-gates.yml` が
同じコマンドを自動実行する（Secret 不要）。

各 Phase の観点は `../docs/ops/OPS_NOTIFY_TEST_PLAN.md`・
`../docs/ops/OPS_FAQ_TEST_PLAN.md`・`../docs/ops/OPS_TICKET_TEST_PLAN.md`・
`../docs/ops/OPS_TICKET_NOTIFICATION_TEST_PLAN.md`・
`../docs/ops/OPS_INCIDENT_TEST_PLAN.md`・
`../docs/ops/OPS_BILLING_TEST_PLAN.md`・
`../docs/ops/OPS_AI_GATEWAY_TEST_PLAN.md`・
`../docs/ops/OPS_RELEASE_TEST_PLAN.md`・
`../docs/ops/OPS_ADMIN_TEST_PLAN.md` に列挙してある。

運用手順:

- 通知センター: `../docs/ops/OPS_NOTIFY_OPERATION.md`
- FAQ CMS: `../docs/ops/OPS_FAQ_OPERATION.md` / `../docs/ops/OPS_FAQ_DATA_MODEL.md`
- 問い合わせ: `../docs/ops/OPS_TICKET_OPERATION.md` /
  `../docs/ops/OPS_TICKET_DATA_MODEL.md` / `../docs/ops/OPS_TICKET_SECURITY.md`
- 問い合わせ通知: `../docs/ops/OPS_TICKET_NOTIFICATION_OPERATION.md` /
  `../docs/ops/OPS_TICKET_NOTIFICATION_DATA_MODEL.md`
- 障害管理: `../docs/ops/OPS_INCIDENT_OPERATION.md` /
  `../docs/ops/OPS_INCIDENT_DATA_MODEL.md` /
  `../docs/ops/OPS_INCIDENT_SECURITY.md`
- 課金運用: `../docs/ops/OPS_BILLING_OPERATION.md` /
  `../docs/ops/OPS_BILLING_DATA_MODEL.md` /
  `../docs/ops/OPS_BILLING_SECURITY.md`
- 返金申請: `../docs/ops/OPS_REFUND_OPERATION.md`
- AI Gateway: `../docs/ops/OPS_AI_GATEWAY_OPERATION.md` /
  `../docs/ops/OPS_AI_GATEWAY_DATA_MODEL.md` /
  `../docs/ops/OPS_AI_GATEWAY_SECURITY.md`
- AI Model 変更: `../docs/ops/OPS_AI_MODEL_CHANGE_RUNBOOK.md`
- AI Kill Switch: `../docs/ops/OPS_AI_KILL_SWITCH_RUNBOOK.md`
- リリース管理: `../docs/ops/OPS_RELEASE_OPERATION.md` /
  `../docs/ops/OPS_RELEASE_DATA_MODEL.md` /
  `../docs/ops/OPS_RELEASE_SECURITY.md` /
  `../docs/ops/OPS_RELEASE_CHECKLIST.md`
- 必須更新: `../docs/ops/OPS_REQUIRED_UPDATE_RUNBOOK.md`
- 管理者アクセス管理: `../docs/ops/OPS_ADMIN_OPERATION.md` /
  `../docs/ops/OPS_ADMIN_DATA_MODEL.md` /
  `../docs/ops/OPS_ADMIN_SECURITY.md`
- 管理者の招待 / 無効化 / MFA 復旧 / アクセスレビュー / 初回オーナー:
  `../docs/ops/OPS_ADMIN_INVITE_RUNBOOK.md` /
  `../docs/ops/OPS_ADMIN_DISABLE_RUNBOOK.md` /
  `../docs/ops/OPS_ADMIN_MFA_RECOVERY_RUNBOOK.md` /
  `../docs/ops/OPS_ADMIN_ACCESS_REVIEW_RUNBOOK.md` /
  `../docs/ops/OPS_ADMIN_BOOTSTRAP_OWNER_RUNBOOK.md`
- Deploy 順序 / ストア提出 / Rollback:
  `../docs/release/RELEASE_DEPLOYMENT_ORDER.md` /
  `../docs/release/STORE_SUBMISSION_RUNBOOK.md` /
  `../docs/release/ROLLBACK_RUNBOOK.md` /
  `../docs/release/OPS6_AI_DEPLOYMENT_ORDER.md`
- 利用者側の導線: `../docs/support/USER_SUPPORT_FLOW.md` /
  `../docs/status/USER_STATUS_FLOW.md`

**Supabase 本番適用・Edge Function Deploy・Cron 設定・Cloudflare Access は
未実施。**
**Guest へのメール通知は未実装。Push はコード実装のみで実配信未確認。**
**障害情報から Push は自動送信しない。実端末での Remote Status も未確認。**
**Ops の返金承認はストア返金実行ではない。外部手続き後も plan を手動変更せず
RevenueCat 再同期で確認する。返金実行機能は実装しない。**
**AI の API Key を Ops / DB へ保存しない。ルーティング変更は Secret の変更では
ない。推定コストは実請求額ではない。実 AI ルーティング切り替えは未確認。**
**Ops の Release 状態は実ストア状態ではない。Store API 連携は未実装。
証明書・鍵・Provisioning Profile を保存しない。実端末更新は未確認。**
コード実装完了と本番利用可能を混同しないこと。
