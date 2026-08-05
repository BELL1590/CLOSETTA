# CLOSETTA 課金運用 セキュリティ設計（OPS-5）

作成: Phase OPS-5

> **Ops の返金承認はストア返金実行ではない。**
> **外部手続き後も plan を手動変更せず RevenueCat 再同期で確認する。**
> **Supabase 本番適用・Edge Deploy・実ストア確認は未実施。**

このファイルに **Secret・Receipt・注文 ID・実メールアドレスを書かないこと。**

---

## 1. 守る資産

| # | 資産 | 影響 |
| --- | --- | --- |
| A1 | RevenueCat Secret API Key | 全顧客の契約情報の閲覧・改変 |
| A2 | Webhook HMAC / Authorization Secret | 偽装した契約更新 |
| A3 | Receipt / 注文 ID | 決済情報の追跡・悪用 |
| A4 | 利用者のメールアドレス | 迷惑メール・なりすまし |
| A5 | `users.plan` | 不正な Premium 付与 |
| A6 | 返金申請の承認権限 | 不正な返金の実行 |
| A7 | 監査ログ | 事後追跡の不能化 |

---

## 2. 脅威と対策

| # | 脅威 | 対策 |
| --- | --- | --- |
| T1 | 一時失敗した Webhook が永久に反映されない | **§1 の修正**。`claim_revenuecat_webhook_event()` が `retry` / stale processing を再 claim する |
| T2 | 同じ event が二重処理されて契約が壊れる | `processed` は何度来ても `already_processed`（200）。再処理しない |
| T3 | 処理中の行を別インスタンスが同時に処理する | `for update` + `processing_started_at` による stale 判定（10 分） |
| T4 | 失敗が無限に再試行される | `attempt_count` を DB 側で加算し、6 回で `failed_terminal` |
| T5 | Webhook の本文・レシートが保存される | **列そのものを作らない**。エラーは固定コードのみ（CHECK） |
| T6 | Ops から plan を直接変更される | **plan を引数に取る RPC を 1 つも作らない**。画面にも操作を置かない |
| T7 | クライアントが user_id を詐称する | body の `user_id` / `plan` を受け取らない。`customer_ref` からサーバーが解決する |
| T8 | 運営付与（admin / promo）が同期で消される | 既存 `apply_revenuecat_subscription()` が `plan_source` を尊重する。0035 でも変更しない |
| T9 | 解約通知だけで Premium が消える | CANCELLATION で即 Free にしない。**現在の active entitlement を正本**にする |
| T10 | Sandbox の契約が本番の Premium になる | `ENVIRONMENT_MISMATCH` として検知し、画面で明示する |
| T11 | 申請者が自分の申請を承認する | CHECK 制約 + RPC の両方で拒否（`OPS_REFUND_SELF_APPROVAL_FORBIDDEN`） |
| T12 | 承認が返金実行と誤解される | 状態を `approved`（承認済み・未手続き）と `completed`（手続き完了）に分離。画面にも注意書きを固定表示 |
| T13 | 返金完了で plan が勝手に変わる | **完了 RPC が plan を触らない**。再同期で確認する導線だけを置く |
| T14 | 同時操作で申請が壊れる | `expected_version` による Optimistic Lock（不一致は 40001） |
| T15 | 注文 ID 全文が保存される | `external_reference_masked` は `^[A-Za-z0-9*\-]{1,24}$`（CHECK） |
| T16 | 再同期が乱用される | DB 側の Rate Limit（Customer 5 分 / 管理者 1 時間 30 回 / 全体 1 日 500 回） |
| T17 | 同じ再同期が二重実行される | `idempotency_key` の部分 unique index |
| T18 | Provider 応答全文が画面・DB へ流れる | 正規化した安全な値だけを返す。結果は固定コード（CHECK） |
| T19 | 監査ログから Receipt・メールが漏れる | 渡すのは customer_ref / public_id / 状態 / 件数 / 文字数のみ。0028 の `assert_no_sensitive_text()` も併用 |
| T20 | Ops に RevenueCat Secret が置かれる | 再同期は Edge Function 経由。**ブラウザに Secret を置かない** |
| T21 | メール検索で利用者が特定される | **メール検索を実装しない**。customer_ref の完全一致のみ |
| T22 | 誤った売上報告 | 価格・通貨を保存していないため **MRR / LTV / 売上額を表示しない** |

---

## 3. Webhook 再処理の安全性

```text
新規            → processing（attempt_count = 1）
processed       → already_processed（200・**再処理しない**）
failed_terminal → terminal（200・再送を止める）
processing      → 10 分以内なら in_progress（503）
                  10 分超なら再 claim
retry           → next_attempt_at を過ぎていれば再 claim
                  まだなら retry_later（503）
```

HTTP 応答:

| 状況 | Status |
| --- | --- |
| 処理成功 / 既に処理済み / 打ち切り済み | 200 |
| 一時失敗・retry_later・in_progress | 502 / 503 |
| 認証失敗 | 401 |
| 恒久的な入力不正（event id / app_user_id 欠落・JSON 不正） | 400 |
| Secret 未設定 | 500 |

**この変更で通知処理そのもの・冪等の考え方は変えていない。**
`processed` の二重処理防止は維持したまま、`retry` だけを再処理できるようにした。

---

## 4. 再同期の安全性

- 呼び出し元は **JWT で特定**する（body の `user_id` を受け取らない）
- Permission（`billing.reconcile`）と AAL2 は **DB 側の RPC が強制**する
  （Edge Function は呼び出し元 JWT のまま RPC を実行して判定を委ねる）
- `customer_ref` → user はサーバー側で解決する
- **plan を指定できない**。RevenueCat の現在状態から決まる値だけを渡す
- `previewOnly = true` は DB を書き換えず差分だけ返す
- Provider レスポンス全文・Receipt・Secret を返さない / 保存しない / ログに出さない

---

## 5. 返金ワークフローの安全性

| 段階 | 権限 | 確認 | 何が起きるか |
| --- | --- | --- | --- |
| 作成 | `refund.request` | - | `draft` |
| 提出 | `refund.request` | - | `pending_review` |
| 承認 | `refund.approve` | 「承認」と入力 | `approved`。**返金は行われない** |
| 却下 | `refund.approve` | - | `rejected`（終端） |
| ストア手続きへ | `refund.complete` | - | `external_action_required` |
| 完了記録 | `refund.complete` | 「完了」と入力 | `completed`。**plan は変更しない** |

- **申請者 ≠ 承認者**（CHECK + RPC）
- 遷移表は DB で固定。表に無い遷移は拒否
- 完了後は「再同期で確認」を促す。plan を書き換える導線は無い

---

## 6. 保存しないもの（設計上、列が無い）

```text
Receipt / 注文 ID 全文 / 取引 ID / Card 情報 / Store アカウント情報 /
メールアドレス / RevenueCat レスポンス全文 / Webhook raw body /
署名 / Authorization / Secret / JWT / 金額 / 通貨
```

---

## 7. 画面表示のルール

- 顧客は `customer_ref`（`CUS-…`）で表す。**User UUID を主表示しない**
- 管理者 ID は先頭 8 文字のみ
- Webhook 一覧に raw app_user_id を出さない（customer_ref に置き換える）
- 不整合は色だけでなくラベル文字で示す
- 運営付与（Override）は警告色にしない（不整合ではないため）
- エラーは固定文言 + 短いコード（`OPS_BILLING_*` / `OPS_REFUND_*`）のみ。
  Provider 応答・SQL・スタックトレースを出さない
- 売上・MRR・LTV を表示しない

---

## 8. Flutter 側（変更なし）

Phase OPS-5 で Flutter に管理機能は追加していない。次を維持している。

- 購入・復元・サブスクリプション管理 URL
- 購入後に Supabase の `plan` を確認してから完了画面へ進む
- **アプリから plan を変更する経路が無い**
- Receipt・注文 ID を表示しない
- FAQ・問い合わせの返金案内は「各ストアが判断する」旨のまま
  （「必ず返金されます」「CLOSETTA が直接返金します」
  「即時に Premium が解除されます」とは書かない）

---

## 9. 残存リスク

| # | 内容 | 扱い |
| --- | --- | --- |
| K1 | 自動返金が無いため、手続きは人手 | 仕様。誤返金を防ぐため意図的 |
| K2 | 価格を保存していないため金額の突合ができない | 仕様。売上表示も行わない |
| K3 | Webhook の stale 判定は 10 分固定 | 運用後に調整 |
| K4 | Rate Limit は DB 実績ベース | インスタンスを跨いでも効く |
| K5 | Chargeback の自動処理は無い | 後続 Phase |
| K6 | メール検索が無いため顧客特定に手間がかかる | 意図的（プライバシー優先） |

---

## 10. 未確認（コードでは完了にできない）

- `0035` の本番適用
- `revenuecat-webhook` の再デプロイ（§1 の修正を反映するため必須）
- `ops-reconcile-revenuecat-subscription` のデプロイ
- RevenueCat Dashboard の Webhook / Entitlement 設定
- Sandbox 購入・復元
- 実ストア返金
- Cloudflare Access / Ops Hosting
