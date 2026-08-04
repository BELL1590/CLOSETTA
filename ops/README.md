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
| `/unauthorized` | - | 権限なし |

Route は Lazy Load で分割している（メイン Bundle を肥大化させない）。

後続 Phase 用（安全な「未実装」表示のみ・ダミーデータなし）:

`/tickets` `/incidents` `/billing` `/ai` `/releases` `/settings`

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

**Phase OPS-NOTIFY（通知センター）・OPS-2（FAQ CMS）のテストは未実施。**
実施予定の項目は `../docs/ops/OPS_NOTIFY_TEST_PLAN.md` と
`../docs/ops/OPS_FAQ_TEST_PLAN.md` に列挙してある。

運用手順:

- 通知センター: `../docs/ops/OPS_NOTIFY_OPERATION.md`
- FAQ CMS: `../docs/ops/OPS_FAQ_OPERATION.md` / `../docs/ops/OPS_FAQ_DATA_MODEL.md`

**Supabase 本番適用・Edge Function デプロイ・Cron 設定は未実施。**
コード実装完了と本番利用可能を混同しないこと。
