# CLOSETTA OPS-5 テスト計画（今回未実施）

作成: Phase OPS-5
状態: **全項目 未実施**

Phase OPS-5 はユーザー指示により **自動テストの実行を後回し**にした。
テストコードは追加・更新したが、**一度も実行していない**。

実施したのは `dart format` / `flutter analyze` / Ops `typecheck` / `lint` /
`build` の 5 つだけである。

> **Ops の返金承認はストア返金実行ではない。**
> **Supabase 本番適用・Edge Deploy・実ストア確認は未実施。返金実行は未実装。**

凡例:

- `unit` = Vitest（`ops/tests/`）または Flutter test（`test/`）
- `guard` = ソース検査（`test/*_guardrail_test.dart` / `ops/tests/*.test.ts`）
- `db` = 実 Supabase（ステージング）での SQL / RPC 実行
- `e2e` = Sandbox 購入・実端末確認

---

## 1. Webhook 再処理（§1 最優先修正）

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| W1 | 新規 event が `processing` で claim される | db | 未実施 |
| W2 | **`processed` の再送が再処理されない**（`already_processed`） | db | 未実施 |
| W3 | **旧 `failed` が `retry` へ移行している** | db | 未実施 |
| W4 | **`retry` の event が再送で再 claim できる** | db | 未実施 |
| W5 | `next_attempt_at` 前の `retry` は `retry_later` | db | 未実施 |
| W6 | `processing` が 10 分以内なら `in_progress` | db | 未実施 |
| W7 | stale な `processing` が再 claim できる | db | 未実施 |
| W8 | `failed_terminal` は `terminal` を返す | db | 未実施 |
| W9 | `attempt_count` が DB 側で加算される | db | 未実施 |
| W10 | 6 回失敗で `failed_terminal` になる | db | 未実施 |
| W11 | Retry 間隔が 1 / 5 / 30 / 120 分 | db | 未実施 |
| W12 | Provider 4xx が `terminal`、5xx が `transient` | guard | 未実施 |
| W13 | **raw body / Receipt / 注文 ID の列が無い** | guard | 未実施 |
| W14 | `last_error_code` が固定形式に限定される | guard | 未実施 |
| W15 | HTTP: processed / already_processed が 200 | guard | 未実施 |
| W16 | HTTP: retry_later / in_progress が 503 | guard | 未実施 |
| W17 | HTTP: 認証失敗が 401 / 入力不正が 400 / Secret 未設定が 500 | guard | 未実施 |
| W18 | ログに body / Secret / Authorization を出さない | guard | 未実施 |
| W19 | body の `user_id` を信用しない（app_user_id は JWT 相当の検証済み値） | guard | 未実施 |
| W20 | 二重処理で `subscriptions` が壊れない | db | 未実施 |

---

## 2. Permission / AAL2 / RLS

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| P1 | 新 Permission 3 つが追加されている | guard | 未実施 |
| P2 | Role 割当が仕様どおり | guard | 未実施 |
| P3 | `billing.read` なしで `/billing` が `/unauthorized` | unit | 未実施 |
| P4 | `billing.reconcile` なしで再同期ボタンが出ない | unit | 未実施 |
| P5 | `refund.request` なしで申請作成が出ない | unit | 未実施 |
| P6 | `refund.approve` なしで承認が出ない | unit | 未実施 |
| P7 | `refund.complete` なしで完了記録が出ない | unit | 未実施 |
| P8 | 非 Admin が RPC を呼ぶと 42501 | db | 未実施 |
| P9 | AAL1 で書き込み RPC が 42501 | db | 未実施 |
| P10 | 全テーブルに INSERT/UPDATE/DELETE ポリシーが無い | guard | 未実施 |
| P11 | `anon` へ grant していない | guard | 未実施 |
| P12 | 全 security definer が `set search_path = public` | guard | 未実施 |
| P13 | `readonly` は `billing.read` のみ | guard | 未実施 |

---

## 3. plan の保護

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| L1 | **plan を引数に取る RPC が無い** | guard | 未実施 |
| L2 | **Ops に plan 変更の UI が無い** | guard | 未実施 |
| L3 | Ops から `users` / `subscriptions` を直接 UPDATE しない | guard | 未実施 |
| L4 | `plan_source = admin` が同期で上書きされない | db | 未実施 |
| L5 | `plan_source = promo` が同期で上書きされない | db | 未実施 |
| L6 | 返金完了で plan が変わらない | db | 未実施 |
| L7 | Flutter から plan を変更する経路が無い | guard | 未実施 |

---

## 4. 契約不整合の検知

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| D1 | Premium だが契約無し → `PLAN_PREMIUM_WITHOUT_ACTIVE_SUBSCRIPTION` | db | 未実施 |
| D2 | 有効契約だが Free → `ACTIVE_SUBSCRIPTION_BUT_PLAN_FREE` | db | 未実施 |
| D3 | 期限切れだが Premium → `SUBSCRIPTION_EXPIRED_BUT_PLAN_PREMIUM` | db | 未実施 |
| D4 | 7 日以上同期なし → `REVENUECAT_SOURCE_STALE` | db | 未実施 |
| D5 | retry / terminal の Webhook → `WEBHOOK_FAILED_OR_RETRYING` | db | 未実施 |
| D6 | Sandbox で Premium → `ENVIRONMENT_MISMATCH` | db | 未実施 |
| D7 | admin / promo → `PLAN_SOURCE_OVERRIDE`（不整合扱いにしない） | db | 未実施 |
| D8 | `will_renew = false` でも期限内なら不整合にしない | db | 未実施 |
| D9 | Override が警告色にならない | unit | 未実施 |
| D10 | **MRR / LTV / 売上額を返さない** | guard | 未実施 |

---

## 5. Reconciliation

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| R1 | `previewOnly = true` で DB を書き換えない | db | 未実施 |
| R2 | `previewOnly = false` で `apply_revenuecat_subscription` を呼ぶ | guard | 未実施 |
| R3 | **body の user_id / plan を受け取らない** | guard | 未実施 |
| R4 | `customer_ref` から user をサーバー側で解決する | guard | 未実施 |
| R5 | 同一 Customer 5 分の Rate Limit | db | 未実施 |
| R6 | 管理者 1 時間 30 回の Rate Limit | db | 未実施 |
| R7 | 全体 1 日 500 回の Rate Limit | db | 未実施 |
| R8 | preview は Rate Limit の対象外 | db | 未実施 |
| R9 | 同じ `idempotencyKey` が同じ Run を返す | db | 未実施 |
| R10 | Provider レスポンス全文を返さない | guard | 未実施 |
| R11 | Receipt / Secret を返さない | guard | 未実施 |
| R12 | before / after が正規化済みの値だけ | guard | 未実施 |
| R13 | Provider 5xx で `retry` になる | db | 未実施 |
| R14 | Secret 未設定で `secret_not_configured` | guard | 未実施 |
| R15 | Ops に RevenueCat Secret が無い | guard | 未実施 |

---

## 6. 返金ワークフロー

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| F1 | 申請を作成できる | db | 未実施 |
| F2 | store / product_id / environment を契約から引き写す | db | 未実施 |
| F3 | `reason_note` 500 文字の境界 | db | 未実施 |
| F4 | 状態遷移表どおりに遷移する | db | 未実施 |
| F5 | 表に無い遷移が拒否される | db | 未実施 |
| F6 | 却下・完了・取消が終端 | db | 未実施 |
| F7 | **申請者本人が承認できない**（CHECK） | db | 未実施 |
| F8 | **申請者本人が承認できない**（RPC） | db | 未実施 |
| F9 | 申請者本人が却下もできない | db | 未実施 |
| F10 | 承認に「承認」の確認入力が必要 | unit | 未実施 |
| F11 | 完了に「完了」の確認入力が必要 | unit | 未実施 |
| F12 | Optimistic Lock（`expected_version`）が効く | db | 未実施 |
| F13 | 成功のたびに version が 1 増える | db | 未実施 |
| F14 | 注文 ID 全文をマスク済み参照に入れられない | db | 未実施 |
| F15 | **完了しても plan が変わらない** | db | 未実施 |
| F16 | 金額・通貨の列が無い | guard | 未実施 |
| F17 | Receipt / メール / Ticket 本文の列が無い | guard | 未実施 |
| F18 | Ticket は public_id で紐づく（本文はコピーしない） | guard | 未実施 |
| F19 | 履歴に本文・メールが入らない | guard | 未実施 |
| F20 | 外部手続きの手順が固定文（DB から URL を受け取らない） | guard | 未実施 |

---

## 7. Ops 画面

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| O1 | 概要が表示される | unit | 未実施 |
| O2 | 取得失敗時に 0 と断定しない | unit | 未実施 |
| O3 | 契約一覧が表示される | unit | 未実施 |
| O4 | customer_ref 完全一致で検索できる | unit | 未実施 |
| O5 | **メール検索の入力欄が無い** | guard | 未実施 |
| O6 | 不整合のみで絞り込める | unit | 未実施 |
| O7 | Webhook 一覧に状態・試行回数が出る | unit | 未実施 |
| O8 | **Webhook に raw body / app_user_id / Receipt が出ない** | guard | 未実施 |
| O9 | **Replay ボタンが無い** | guard | 未実施 |
| O10 | Preview 再同期と本再同期が分かれている | unit | 未実施 |
| O11 | 返金一覧・詳細に状態履歴が出る | unit | 未実施 |
| O12 | 申請者・承認者が先頭 8 文字のみ | guard | 未実施 |
| O13 | 自己承認時に理由が画面へ出る | unit | 未実施 |
| O14 | **MRR / LTV / 売上が表示されない** | guard | 未実施 |
| O15 | エラーが固定文言 + コードのみ | unit | 未実施 |
| O16 | Provider 応答・SQL を表示しない | guard | 未実施 |
| O17 | **plan 変更ボタンが無い** | guard | 未実施 |
| O18 | 承認が返金実行ではない旨が表示される | unit | 未実施 |

---

## 8. Ticket 連携

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| T1 | `premium_billing` の Ticket に課金導線が出る | unit | 未実施 |
| T2 | 他カテゴリでは出ない | unit | 未実施 |
| T3 | `billing.read` が無ければ出ない | unit | 未実施 |
| T4 | **User ID を画面入力させない** | guard | 未実施 |
| T5 | **Ticket 本文をコピーしない** | guard | 未実施 |
| T6 | Ticket の状態を自動変更しない | guard | 未実施 |

---

## 9. Flutter（維持の確認）

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| A1 | 購入後に Supabase の plan を確認する経路が残っている | guard | 未実施 |
| A2 | サブスクリプション管理 URL が残っている | guard | 未実施 |
| A3 | **アプリから plan を変更する経路が無い** | guard | 未実施 |
| A4 | **Receipt / 注文 ID を表示しない** | guard | 未実施 |
| A5 | Flutter に管理画面を追加していない | guard | 未実施 |
| A6 | FAQ の返金案内が「各ストアが判断」のまま | guard | 未実施 |
| A7 | **「必ず返金されます」を書かない** | guard | 未実施 |
| A8 | **「CLOSETTA が直接返金します」を書かない** | guard | 未実施 |
| A9 | **「即時に Premium が解除されます」を書かない** | guard | 未実施 |

---

## 10. 監査

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| U1 | 再同期・返金の各操作が監査に残る | db | 未実施 |
| U2 | 監査ログに Receipt が入らない | guard | 未実施 |
| U3 | 監査ログに注文 ID 全文が入らない | guard | 未実施 |
| U4 | 監査ログにメールが入らない | guard | 未実施 |
| U5 | 監査ログに Provider 応答全文が入らない | guard | 未実施 |
| U6 | 監査ログに Secret / JWT が入らない | guard | 未実施 |
| U7 | メモは文字数だけを記録する | guard | 未実施 |

---

## 11. 今回追加・更新したテストコード

| ファイル | 変更内容 | 状態 |
| --- | --- | --- |
| `test/billing_ops_guardrail_test.dart` | 新規追加（Webhook 再処理 / plan 保護 / 非保存項目 / Flutter 維持） | **未実行** |
| `ops/tests/billingContent.test.ts` | 新規追加（遷移・自己承認・ラベル・画面検査） | **未実行** |
| `ops/tests/appMeta.test.ts` | `billing` を available 側へ移動 | **未実行** |
| `test/revenuecat_edge_guardrail_test.dart` | Webhook の状態・再処理の検査を追加 | **未実行** |
| `test/v1_wording_guardrail_test.dart` | 返金の断定表現の禁止を追加 | **未実行** |

**`ops/tests/` と `test/` の全件を実行して緑にするまで、OPS-5 は
検証済みとしない。**

---

## 12. 実環境確認（コードでは完了にできない）

| # | 項目 | 状態 |
| --- | --- | --- |
| E1 | `0035` の本番 / ステージング適用 | **未実施** |
| E2 | `revenuecat-webhook` の再デプロイ（§1 修正版） | **未実施** |
| E3 | `ops-reconcile-revenuecat-subscription` のデプロイ | **未実施** |
| E4 | RevenueCat Dashboard の Webhook 設定 | **未確認** |
| E5 | RevenueCat Entitlement 設定 | **未確認** |
| E6 | ストア商品の作成 | **未確認** |
| E7 | Sandbox 購入・復元 | **未確認** |
| E8 | 一時失敗 → 再送での再処理（実 Webhook） | **未確認** |
| E9 | 実ストア返金 | **未実施**（自動返金は**未実装**） |
| E10 | Cloudflare Access / Ops Hosting | **未実施** |
