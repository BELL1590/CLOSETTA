# CLOSETTA リリース Deploy 順序（OPS-7）

作成: Phase OPS-7

> **Ops で「公開済み」と記録しても、ストアで公開されたことにはならない。**
> **Store API 連携は未実装。** ストアの操作は人が行う。
> **本番適用・Edge Deploy・実端末更新確認は未実施。**

---

## 全体の順序

```text
1. Ops で Release を作成（Checklist が展開される）
2. migration を Staging → Production の順で適用
3. Edge Function を Deploy
   （AI は OPS6_AI_DEPLOYMENT_ORDER.md の順序を守る）
4. Secret / Cron を設定
5. Smoke Test
6. Ops で Checklist を完了
7. 別管理者が承認
8. ストアへ提出（STORE_SUBMISSION_RUNBOOK.md）
9. 審査結果を Ops へ記録
10. ストア公開確認を記録
11. 段階配信 → 公開を記録
12. 必要なら更新ポリシーを作る
13. 必要なら告知（自動送信しない）
```

---

## 1. Ops で Release を作成する

- `/releases/new`
- Version Name（SemVer）と Build Number（整数）を pubspec と揃える
- Commit SHA を記録する（hex のみ）

---

## 2. migration を適用する

```text
Staging へ適用 → 確認 → Production へ適用
```

**適用前に、空の DB への Fresh 適用が通ることを確認する。**

```bash
supabase start
supabase db reset      # 0001〜0039 を順番に適用
supabase db lint       # error 0 であること
```

Phase OPS-HARDEN-1 でこの手順を実行し、38 件すべての適用と
`db lint` error 0 を確認した（`MIGRATION_FRESH_APPLY_REPORT.md`）。
**`0001〜0038` は Freeze 済み。以後の修正は `0039` 以降で行う。**

Phase OPS-HARDEN-2（2026-08-08）で `0039` を追加し、
**`0001〜0039` の 39 / 39 適用と `db lint` error 0** を確認した。
`0001〜0038` に差分は 1 件も入れていない。

Docker が使えない環境では、同等の Fresh 適用をローカル PostgreSQL で行える。

```bash
supabase/tests/local_harness/run_db_checks.sh   # 39/39 適用 + 権限回帰テスト
```

- 適用する番号を Checklist へ記録する
- 新規テーブルの RLS を必ず確認する
- Rollback 手順を先に決めておく（ROLLBACK_RUNBOOK.md）

現時点で本番未適用の migration:

```text
0028〜0039
```

`0039` は public schema の Table 権限 Correction（`anon` / `authenticated` から
TRUNCATE / REFERENCES / TRIGGER を除去）。新しいテーブルは作らない。
適用後は `OPS_HARDENING_PRIVILEGE_REPORT.md` §3 の SQL で
ACL と Default ACL を再測定し、TRUNCATE / REFERENCES / TRIGGER が
0 になっていることを確認する。

`0038`（管理者アクセス管理）を適用したら、
**Ops を触る前に管理者系 Edge Function を Deploy する**（§3.1）。
Deploy 前は Ops の `/settings` から招待・無効化・MFA 復旧を実行できない
（参照はできる）。

---

## 3. Edge Function を Deploy する

Verify JWT の設定を間違えないこと。
**全 48 関数の一覧は `EDGE_FUNCTION_AUTH_MATRIX.md`**（Verify JWT /
認証方式 / 必要 Secret / 呼出し元）。`supabase/config.toml` にも
全関数を明示宣言してある（宣言漏れは既定 ON になる）。

Deploy 前に静的検証を通す。

```bash
for f in $(find supabase/functions -mindepth 2 -maxdepth 2 -name 'index.ts' | sort); do
  deno check --no-lock "$f"
done
```

| 種別 | Verify JWT |
| --- | --- |
| 公開 API（`get-public-service-status` / `get-public-faq-snapshot` / `get-public-release-policy`） | **OFF** |
| Cron 用（`send-notification-jobs` / `publish-scheduled-faq` / `process-support-ticket-notifications` / `process-scheduled-incidents` / `maintain-ai-ops-data`） | **OFF**（専用 Secret Header で保護） |
| Webhook（`revenuecat-webhook` / `admob-reward-ssv`） | OFF（署名検証あり） |
| それ以外 | **ON** |

AI 系は **必ず** `OPS6_AI_DEPLOYMENT_ORDER.md` の順序で進める。

```text
1. 0036 適用
2. ai-provider-health だけ先行 Deploy
3. Model Health 確認
4. active / selectable へ昇格
5. AI 実行 3 関数を Deploy
6. Runtime Config / Fallback / Kill Switch を確認
7. maintain-ai-ops-data を Deploy
8. AI_OPS_CRON_TOKEN / Cron を設定
```

### 3.1 管理者系（OPS-8）

`0038` を適用したあとに Deploy する。**Verify JWT は ON。**

```text
invite-ops-admin
resend-ops-admin-invite
cancel-ops-admin-invite
disable-ops-admin
reactivate-ops-admin
request-ops-admin-mfa-reset
execute-ops-admin-mfa-reset
```

前提:

- Supabase Auth の **SMTP 設定**が済んでいること（招待メールに必要）
- **オーナーが 2 名以上**いること
  （`../ops/OPS_ADMIN_BOOTSTRAP_OWNER_RUNBOOK.md`）

注意:

- **管理者の無効化は CLOSETTA アカウントの削除ではない**
- 無効化は **DB の `is_active = false` を先に確定**してから Auth Ban。
  Access Token が残っていても DB 側判定で即遮断される
- **Auth Ban に失敗しても管理者権限を Active へ戻さない**
- **MFA Factor を `auth.mfa_factors` から直接 DELETE しない**
- **招待メールの実送信・Auth Ban・MFA 復旧はまだ本番で確認していない**

---

## 4. Secret と Cron を設定する

**値そのものは Checklist にも Docs にも書かない。**
設定済みかどうかだけを記録する。

現時点で未設定の Secret / Cron:

```text
SUPPORT_NOTIFICATION_CRON_TOKEN
INCIDENT_CRON_TOKEN
AI_OPS_CRON_TOKEN
FCM / APNs の本番設定
Supabase Auth の SMTP（管理者招待メール）
```

---

## 5. Smoke Test

- 主要な Edge Function が 200 を返すこと
- 公開 API が Snapshot を返すこと
- 認証・課金・Push・AI が動くこと

---

## 6〜7. Checklist と承認

- 実際に確認した項目だけを「確認済み」にする
- 必須項目の免除は owner のみ。理由の記録が必須
- **別の管理者**が承認する（作成者本人は不可）

---

## 8〜11. ストア（Ops の外）

`STORE_SUBMISSION_RUNBOOK.md` を参照。

Ops へ記録するのは、ストアの画面で確認した結果だけ:

```text
提出記録済み → 審査中（記録） → ストア承認（記録）
→ ストア公開確認 → 配信中（記録） → 公開中（記録）
```

**ストア公開確認が済んでいないと、配信中・公開中へは進めない。**

---

## 12. 更新ポリシー

- 任意更新は推奨 Build Number だけで作れる
- 必須更新は `../ops/OPS_REQUIRED_UPDATE_RUNBOOK.md` の条件をすべて満たす

---

## 13. 告知

**自動送信しない。** 通知センターで dryRun → テスト送信 → 二段階確認。
遷移先は `/whats-new` などの固定 Route のみ。

---

## 未実施

この順序は本番でまだ 1 度も実行していない。
ローカルでの Fresh 適用と静的検証だけが済んでいる
（`OPS_HARDENING_BASELINE.md`）。
Supabase 本番適用、Edge Function のデプロイ、ストアへの実提出、
実端末での更新確認はいずれも未実施。
管理者招待メールの実送信・Auth Ban・実 MFA 復旧も未確認。
