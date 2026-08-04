# CLOSETTA Ops Threat Model

作成: Phase OPS-0
対象: `ops/`（管理Web）と、それが触る Supabase の管理者系オブジェクト

---

## 1. 守る資産

| # | 資産 | 影響 |
| --- | --- | --- |
| A1 | 利用者の個人データ（アイテム画像・購入金額・着用記録・メール） | プライバシー侵害 |
| A2 | 管理者権限そのもの（`admin_users`） | 全資産への到達 |
| A3 | 監査ログ（`admin_audit_logs`） | 事後追跡の不能化 |
| A4 | Push 配信基盤 | 全利用者への不正配信・信用失墜 |
| A5 | 課金・返金（RevenueCat / `subscriptions`） | 金銭被害 |
| A6 | AI Provider 設定・API キー | 費用流出・悪用 |
| A7 | `service_role` キー | 全 RLS の無効化 |

---

## 2. 想定する攻撃者

| # | 攻撃者 | 前提能力 |
| --- | --- | --- |
| T1 | 一般利用者 | 正規の Supabase Auth セッションを持つ |
| T2 | 外部の第三者 | 認証なし。Ops の URL は知りうる |
| T3 | 管理者アカウントの窃取者 | 管理者のメール / パスワードを持つ。TOTP は持たない |
| T4 | 権限の低い管理者 | `support` / `readonly` などの正規セッション |
| T5 | 悪意ある / 誤操作の高権限管理者 | `owner` の正規セッション |
| T6 | Ops の配信物への介入者 | ブラウザ側の JS を書き換えられる |

---

## 3. 脅威と対策

### STRIDE 別

| ID | 脅威 | 種別 | 対策 | 実装 |
| --- | --- | --- | --- | --- |
| R1 | 一般利用者が Ops にログインし管理データを読む | 権限昇格 | `get_current_admin_context()` が `admin_users` を見て 42501。UI は `/unauthorized` | `0028` |
| R2 | UI の JS を書き換えて Dashboard を表示する | 改ざん | UI 表示を書き換えてもデータ取得 RPC / RLS が拒否する。UI は判定に使わない | `0028` + `ops/` |
| R3 | パスワードだけを盗んだ攻撃者が管理操作する | なりすまし | `has_admin_permission()` が `aal2` を必須にする。AAL1 では permissions が空 | `0028` |
| R4 | `support` が返金・監査ログを見る | 権限昇格 | Role → Permission マッピング。`support` に `refund.approve` / `audit.read` を与えない | `0028` |
| R5 | ブラウザから自分を `owner` に昇格させる | 権限昇格 | `admin_users` に insert/update/delete ポリシーが存在しない。付与は Supabase 側のみ | `0016` + `0028` |
| R6 | 監査ログを改ざん・削除して痕跡を消す | 否認 | `admin_audit_logs` に UPDATE / DELETE ポリシーなし。`authenticated` へ INSERT 権限も与えない | `0028` |
| R7 | 偽の監査ログを大量に入れる | 否認 | `log_admin_audit()` は `auth.uid()` の管理者行からのみ actor を決める。actor をクライアントが指定できない | `0028` |
| R8 | 監査ログに Token / メール全文が残り二次漏洩する | 情報漏洩 | `assert_no_sensitive_text()` がメール形・JWT 形・`service_role` を含む値を拒否 | `0028` |
| R9 | `service_role` が Ops のバンドルに混入する | 情報漏洩 | `VITE_` 接頭辞のみ Vite が埋め込む。`.env.example` に禁止事項を明記し、バンドル検査テストを置く | `ops/` |
| R10 | 外部の第三者が Ops のログイン画面へ到達する | 探索 | 本番は Cloudflare Access で認証前に遮断。Supabase Auth はその後段 | 外部設定（未確認） |
| R11 | エラー画面に SQL / 内部詳細が出て構造が漏れる | 情報漏洩 | Ops のエラー表示は固定文言 + Error Code のみ。例外全文を出さない | `ops/` |
| R12 | 退職者・無効化した管理者が使い続ける | 権限昇格 | `is_active = false` で `is_admin()` / `has_admin_permission()` の両方が false になる | `0028` |
| R13 | 管理者が Push を全利用者へ誤爆する | 誤操作 | 既存の dryRun / idempotency key / Rate Limit / Deep Link allowlist を維持。Ops からの配信は OPS-NOTIFY まで実装しない | 既存 |
| R14 | Ops から AI キーが読める | 情報漏洩 | AI キーは Supabase Secrets のみ。RPC も Edge Function も値を返さない | 既存 |
| R15 | CSRF で管理 RPC を実行される | 改ざん | Supabase は Cookie ではなく Authorization ヘッダの JWT を使う。ブラウザが自動付与しない | 既存 |
| R16 | 管理者のセッションが長時間有効なまま放置される | なりすまし | Cloudflare Access の Session Duration + Ops のログアウトで全キャッシュ破棄 | `ops/` + 外部設定 |

---

## 4. 残存リスク（受容 / 後続Phase）

| # | 内容 | 扱い |
| --- | --- | --- |
| K1 | `owner` の悪意ある操作は技術的に止められない | 監査ログで事後追跡。二人承認は後続Phase |
| K2 | 監査ログに `ip_hash` を入れる経路が今回はない（ブラウザから取れず、詐称可能なため受け取らない） | Edge Function / Cloudflare 経由で入れるのは後続Phase |
| K3 | Cloudflare Access は本番設定が未実施 | 外部設定として `CLOUDFLARE_ACCESS_SETUP.md` に手順のみ。**未確認** |
| K4 | Ops の CSP / セキュリティヘッダはホスティング側設定 | ホスティング未確定のため **未確認** |
| K5 | Edge Functions の CORS は `*` のまま | 既存の挙動を変えないため今回は据え置き。JWT 必須のため権限昇格には直結しない。`EXISTING_GAP_ANALYSIS.md` の `security_risk` に記載 |
| K6 | MFA のリカバリはバックアップ factor の追加登録のみ（リカバリコードは Supabase が提供しない） | 手順を `/mfa` 画面と Docs に明記 |

---

## 5. 検証済み / 未検証

**コードで検証済み（テストあり）**

- 非管理者・無効化管理者の 403
- AAL1 での権限空・Dashboard 不可
- 監査ログの直接 INSERT / UPDATE / DELETE 不可
- Role 別 Permission
- `service_role` がブラウザ Bundle に含まれないこと
- 既存 Push Broadcast の安全策が維持されていること

**未検証（実サービス必須）**

- Cloudflare Access の実挙動
- 実 Supabase での TOTP 登録・Challenge
- 本番 Ops ドメインの配信・TLS・ヘッダ
