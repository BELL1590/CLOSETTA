# CLOSETTA 品質ベースライン（OPS-HARDEN-1）

確立日: 2026-08-06
Base Commit: `4a72c7c299456a87c6b53ec29019b94d87419c91`
Branch: `claude/new-session-do2yk2`

OPS-0〜OPS-8 で積み上げたコードに対して、**初めて全自動テストを実行し、
空の DB へ migration を通した**時点の基準線。

---

## 1. ベースライン

| 項目 | 状態 |
| --- | --- |
| `dart format --output=none --set-exit-if-changed .` | 成功（差分なし） |
| `flutter analyze` | 成功（No issues found!） |
| `flutter test` | **1638 / 1638 成功**（skip 0 / fail 0・122 ファイル） |
| Ops `npm ci` | 成功 |
| Ops `npm run typecheck` | 成功 |
| Ops `npm run lint` | 成功（警告 0） |
| Ops `npm test` | **530 / 530 成功**（skip 0 / fail 0・17 ファイル） |
| Ops `npm run build` | 成功 |
| Edge Function `deno check` | **48 / 48 成功** |
| Migration Fresh 適用 | **0001〜0038 の 38 件すべて成功** |
| `supabase db lint` | error **0** |
| Secret 実値の混入 | 0 件（§4） |

**この水準を下回る変更を main へ入れない。**

---

## 2. 品質ゲート

`.github/workflows/quality-gates.yml` が push / pull_request で
上記のうち Secret 不要なものを自動実行する。

| Job | 内容 |
| --- | --- |
| `flutter` | pub get → format → analyze → test |
| `ops` | npm ci → typecheck → lint → test → build |
| `edge-functions` | 全 Function の `deno check` |

- **Secret を一切必要としない**
- Flutter は `3.44.8`、Node は `22` に固定
- `continue-on-error` は使わない（失敗を無視しない）
- Supabase ローカル DB テストは Docker の所要時間・安定性を見て
  別 Workflow へ分離してよい（現時点では未追加）

---

## 3. Migration Freeze

`0001〜0038` を **Freeze** する。

- 以後の修正は原則 `0039` 以降の Correction Migration
- **既に適用済みの環境が 1 つでも見つかった場合は、
  過去 migration を変更せず Correction Migration を追加する**

今回 `0032` / `0033` / `0037` を直接修正できたのは、本番・Staging の
いずれにも未適用だったため（`MIGRATION_FRESH_APPLY_REPORT.md` §3）。

---

## 4. セキュリティ走査

```bash
rg -n --hidden "BEGIN PRIVATE KEY|BEGIN CERTIFICATE|service_role|eyJhbGciOi|AIza[0-9A-Za-z_-]+|sk-[A-Za-z0-9]" .
rg -n "..." ops/dist build
```

| 対象 | 実 Secret |
| --- | --- |
| ソース全体 | **0 件** |
| `ops/dist`（Build 成果物） | **0 件** |
| `build/`（Flutter） | 未生成 |

検出されたが問題ないもの（**文字列名と実値の区別**）:

| 検出 | 判定 |
| --- | --- |
| `-----BEGIN PRIVATE KEY-----` in `send-notification-jobs` / `send-admin-test-notification` | PEM を **パースするための文字列リテラル**。鍵そのものは Edge Secret |
| `AIza...` in `lib/firebase_options.dart` / `android/app/google-services.json` | Firebase のクライアント識別子。**設計上公開される値**で、保護は Firebase 側のルールで行う |
| `service_role` という語 | 変数名・コメント・Docs のみ。**値は 0 件**、Ops Bundle にも 0 件 |
| `GEMINI_API_KEY` 等の環境変数名 | 設定項目名。値は含まれない |
| `eyJhbGciOi` / `BEGIN PRIVATE KEY` in `test/ui9_global_qa_test.dart` / Docs | 走査テスト・手順書の検査パターン |

---

## 5. 高リスク回帰の固定状況（§10）

いずれも自動テストで固定済み（`flutter test` / `npm test` に含まれる）。

| 領域 | 固定している内容 |
| --- | --- |
| Notification | Push route allowlist（`admin_broadcast` / `support_reply` 許可・任意 Route 拒否）、Outbox の queued と端末到達を混同しない |
| FAQ | Draft / 未到達 scheduled / archived を公開 Snapshot に入れない、HTML・外部 URL 拒否、Cache / 同梱 Fallback |
| Ticket | Guest Token は hash のみ保存、public_id 単独で閲覧不可、Internal Note 非公開、Outbox 冪等 |
| Incident | Internal Note 非公開、Critical でもアプリ全体を止めない、Push 自動送信なし |
| Billing | failed Webhook 再処理、processed の二重処理なし、plan 直接変更なし、Refund 自己承認拒否 |
| AI | disabled 判定が Credit 消費より前、Fallback 最大 1 回、Secret / Prompt / 画像 非保存、Pricing 未設定なら Cost なし |
| Release | Build Number（整数）比較、required の Store 確認 / 承認 / Grace、Cache Fail-open、Store URL は固定設定 |
| Admin | 最終 Owner 保護、DB 無効化が Auth Ban より先、Ban 失敗で Active へ戻さない、MFA Factor の直接 SQL 削除なし、Full Email / Invite Token 非保存 |

加えて、ローカル DB で **実際に SQL を実行して**次を確認した
（`MIGRATION_FRESH_APPLY_REPORT.md` と本ファイル §6）。

---

## 6. ローカル DB 統合確認の結果

| 確認 | 結果 |
| --- | --- |
| public スキーマの RLS 無効テーブル | 0 件 |
| anon への管理テーブル SELECT | 0 件 |
| authenticated への管理テーブル INSERT / UPDATE / DELETE | 0 件 |
| service_role 専用 RPC を authenticated から実行 | 権限不足で拒否 |
| AAL1 の管理者 | `has_admin_permission` = false / permissions = `[]` |
| AAL2 の owner | Role の Permission のみ（34 件） |
| 管理者でない利用者 | すべて false |
| 無効化した管理者（Token 残存を想定） | `has_admin_permission` = false / `get_ops_admins()` = null |
| 最終 Active Owner の無効化 | `OPS_ADMIN_LAST_OWNER_PROTECTED` |
| 最終 Active Owner の降格 | `OPS_ADMIN_LAST_OWNER_PROTECTED` |
| 自分自身の無効化 / Role 変更 | `OPS_ADMIN_SELF_CHANGE_FORBIDDEN` |
| 申請者本人による承認 | `OPS_ADMIN_SELF_APPROVAL_FORBIDDEN` |
| 別管理者による承認 | 成功 |
| 招待で `owner` を指定 | `OPS_ADMIN_INVALID_ROLE` |
| 招待の再送 | 5 回まで許可 / 6 回目以降と 15 分以内は `OPS_ADMIN_INVITE_RATE_LIMITED` / accepted は `OPS_ADMIN_INVITE_FAILED` |
| 無効化 → Ban 失敗 | `is_active` は false のまま / `auth_ban_state` = `ban_failed` / Auth User は残存 |
| 承認なしの再有効化 | 拒否 |
| 楽観ロック | version 不一致で `OPS_ADMIN_VERSION_CONFLICT`（sqlstate 40001） |
| 監査の秘密情報 | メール・`email` / `factorId` metadata をすべて拒否 |
| 公開 Status Snapshot | `internal` を含まない |
| Permission Matrix | `readOnly: true` / 書き込み RPC 0 件 |
| 危険な列名（api_key / jwt / mfa_secret / factor_id / receipt / password 等） | 0 件（`*_hash` / `*_masked` は除外して判定） |

---

## 7. 未実施 / 本番 BLOCKER

- 本番・Staging Supabase への migration 適用
- Edge Function の Deploy と Cron 稼働
- 管理者招待メールの実送信 / Auth Ban / MFA Factor 削除
- RevenueCat / Gemini / FCM・APNs の実 API
- App Store / Google Play の操作、実端末 E2E
- GitHub Actions の実行（Workflow 追加のみ）

**本番公開: BLOCKED**

---

# 追記: Phase OPS-HARDEN-2（2026-08-08）

Base Commit: `9c9a1b30cc6c579a75a7f1763b9ad431b90da392`
Branch: `claude/new-session-do2yk2`

新機能は追加していない。`0001〜0038` は Freeze したまま差分 0。

## A. 更新後のベースライン

| 項目 | 状態 |
| --- | --- |
| `dart format --output=none --set-exit-if-changed .` | 成功（差分なし） |
| `flutter analyze` | 成功（No issues found!） |
| `flutter test` | **1639 / 1639 成功**（skip 0 / fail 0） |
| Ops `npm ci` / `typecheck` / `lint` / `build` | 成功 |
| Ops `npm test` | **537 / 537 成功**（skip 0 / fail 0・18 ファイル） |
| Edge Function `deno check` | **48 / 48 成功** |
| Migration Fresh 適用 | **0001〜0039 の 39 件すべて成功** |
| `supabase db lint` | error **0** |
| Secret 実値の混入 | 0 件 |
| **GitHub Actions 品質ゲート** | **実走して 3 Job すべて green** |

**この水準を下回る変更を main へ入れない。**

Flutter は 1638 → 1639 になっているが、テストは追加していない。
OPS-HARDEN-1 と実行環境（Flutter 3.44.8 / Dart 3.12.2）が異なるための差。

## B. Known Issue の解消

OPS-HARDEN-1 で残していた次の Known Issue を migration `0039` で解消した。

```text
anon / authenticated への TRUNCATE / REFERENCES / TRIGGER
  Before: 各 33 relation
  After : 各 0
```

Default ACL も補正したため、将来の新規 Table で再発しない。
`SELECT / INSERT / UPDATE / DELETE` と `service_role` の権限は変更していない。

詳細と Before / After の実測値は
`OPS_HARDENING_PRIVILEGE_REPORT.md`。

## C. 追加した検証

| 検証 | 場所 |
| --- | --- |
| DB 権限回帰テスト（Catalog 実測 + 実際に `set role` して実行） | `supabase/tests/local_harness/privilege_regression_test.sql` |
| Docker 無しの Fresh 適用ハーネス | `supabase/tests/local_harness/reset_local_db.sh` |
| `supabase/config.toml` の宣言漏れ検出 | `ops/tests/edgeFunctionConfig.test.ts` |

権限回帰テストは、わざと権限を戻すと落ちることを確認済み（negative control）。

## D. 残っている Known Issue

- legacy 33 relation への `anon` の CRUD GRANT（RLS で実効遮断済み・§10.1）
- `supabase_admin` の Default ACL は対象外（public に Table を作らない・§10.2）
- Sequence / Function の Default ACL は現行設計のまま（§10.3）

いずれも `OPS_HARDENING_PRIVILEGE_REPORT.md` §10 に根拠付きで記載。

## E. 未実施 / 本番 BLOCKER（変更なし）

- 本番・Staging Supabase への migration 適用
- Edge Function の Deploy と Cron 稼働
- 管理者招待メールの実送信 / Auth Ban / MFA Factor 削除
- RevenueCat / Gemini / FCM・APNs の実 API
- App Store / Google Play の操作、実端末 E2E

GitHub Actions の実行は **完了**（`GITHUB_ACTIONS_QUALITY_GATE_REPORT.md`）。

**本番公開: BLOCKED**
