# CLOSETTA Ops 環境方針（Dev / Staging / Production）

作成: Phase OPS-0

---

## 1. 環境一覧

| | Dev（ローカル） | Staging | Production |
| --- | --- | --- | --- |
| Ops URL | `http://localhost:5173` | 未確定 | `https://ops.closetta.net`（**未確定**） |
| Cloudflare Access | 省略可 | 必須 | **必須** |
| Supabase Project | 開発用 or ローカル | Staging | 本番 |
| Ops が持つキー | anon key のみ | anon key のみ | anon key のみ |
| service_role | **持たない** | **持たない** | **持たない** |
| MFA / AAL2 | 必須（コードで強制） | 必須 | 必須 |
| 管理者アカウント | 開発用アカウント | 検証用アカウント | 実運用アカウント |
| 監査ログ | 開発 DB へ記録 | Staging DB | 本番 DB |

Staging / Production の Supabase Project、Ops のホスティング先、ドメインは
**いずれも未確定**であり、この文書では方針だけを固定する。決まるまで
「未確認」として扱い、完了扱いしない。

---

## 2. `VITE_APP_ENV`

`ops/.env.example` の `VITE_APP_ENV` に `local` / `staging` / `production` の
いずれかを入れる。Ops の System 画面とヘッダに表示し、
本番以外では環境バッジを常時表示して取り違えを防ぐ。

---

## 3. 環境変数

### Ops（ブラウザへ届く。すべて公開情報として扱う）

```text
VITE_APP_ENV=local
VITE_SUPABASE_URL=
VITE_SUPABASE_ANON_KEY=
VITE_OPS_API_BASE_URL=
VITE_BUILD_SHA=
```

### ブラウザへ置いてはいけないもの

```text
SUPABASE_SERVICE_ROLE_KEY
AI_API_KEY / GEMINI_API_KEY / OPENAI_API_KEY
REVENUECAT_WEBHOOK_SECRET
FCM_SERVICE_ACCOUNT
APNS_PRIVATE_KEY
WEATHER_API_KEY
```

Vite は `VITE_` 接頭辞の変数だけをバンドルへ埋め込む。上記は接頭辞を付けない
運用に加え、`ops/tests/env-safety.test.ts` で「`.env.example` に禁止キーが
現れないこと」「ソースに `service_role` 相当の参照がないこと」を機械的に検査する。

### Supabase Edge Functions（サーバー側のみ）

既存どおり Supabase Secrets で管理する。Ops からは値を読めない。

---

## 4. Secret の置き場所

| Secret | 置き場所 | Git |
| --- | --- | --- |
| Supabase anon key | Ops のビルド環境変数 | 入れない（`.env` は ignore） |
| Supabase service_role | Supabase / Edge Functions のみ | **絶対に入れない** |
| AI キー | Supabase Secrets | **絶対に入れない** |
| RevenueCat Webhook secret | Supabase Secrets | **絶対に入れない** |
| FCM / APNs | Supabase Secrets | **絶対に入れない** |
| Cloudflare Access の設定値 | Cloudflare ダッシュボード | **絶対に入れない** |

`ops/.gitignore` で `.env` / `.env.*`（`.env.example` を除く）を除外する。

---

## 5. Supabase Project の分離方針

- Dev / Staging / Production は **別 Project** とする。
- migration は `supabase/migrations/` の連番を全環境へ同じ順で適用する。
- 本番へ先に手で SQL を当てない（順序が崩れる）。
- 管理者行（`admin_users`）は環境ごとに別で、コピーしない。

---

## 6. デプロイ経路（方針・未実施）

```text
git push (claude/new-session-do2yk2)
  → Flutter: codemagic.yaml（既存）
  → Ops: 未確定（静的ホスティング + Cloudflare Access）
  → Supabase: supabase db push / Dashboard から migration 適用
```

`.github/` は存在しないため、Ops 用の CI は今回追加していない。
追加する場合は「typecheck → lint → test → build」を最低限とする。

---

## 7. ローカル開発手順

```bash
cd ops
cp .env.example .env
# VITE_SUPABASE_URL / VITE_SUPABASE_ANON_KEY を開発用 Project の値で埋める
npm install
npm run dev
```

ローカルでは Cloudflare Access を省略できるが、**MFA/AAL2 は省略できない**
（コードで強制しているため、開発用アカウントにも TOTP 登録が必要）。

---

## 8. 未確認一覧

| # | 項目 | 状態 |
| --- | --- | --- |
| 1 | Ops の本番ドメイン・DNS | **未確定** |
| 2 | Ops のホスティング先 | **未確定** |
| 3 | Staging Supabase Project | **未確定** |
| 4 | Cloudflare Access の実設定 | **未実施** |
| 5 | 本番への `0028` 適用 | **未実施** |
| 6 | 本番管理者の TOTP 登録 | **未実施** |
