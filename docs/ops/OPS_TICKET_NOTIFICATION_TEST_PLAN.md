# CLOSETTA OPS-3.1 テスト計画（今回未実施）

作成: Phase OPS-3.1
状態: **全項目 未実施**

Phase OPS-3.1 はユーザー指示により **自動テストの実行を後回し**にした。
テストコードは追加・更新したが、**一度も実行していない**。

実施したのは `dart format` / `flutter analyze` / Ops `typecheck` / `lint` /
`build` の 5 つだけである。

> **Guest へのメール通知は未実装。**
> **Push はコード実装のみで実配信未確認。**
> **Supabase 本番反映・Cron 設定は未実施。**

凡例:

- `unit` = Vitest（`ops/tests/`）または Flutter test（`test/`）
- `guard` = ソース検査（`test/*_guardrail_test.dart` / `ops/tests/*.test.ts`）
- `db` = 実 Supabase（ステージング）での SQL / RPC 実行
- `e2e` = 実端末での受信・遷移

---

## 1. 未読管理

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| R1 | 運営返信が利用者未読になる | db | 未実施 |
| R2 | 利用者返信が運営未読になる | db | 未実施 |
| R3 | 自分の投稿は自分の未読にならない | db | 未実施 |
| R4 | **内部メモが未読件数に入らない** | db | 未実施 |
| R5 | `is_visible_to_user = false` が未読に入らない | db | 未実施 |
| R6 | read state が無いと全件未読になる | db | 未実施 |
| R7 | 既読化で未読が 0 になる | db | 未実施 |
| R8 | 既読位置が巻き戻らない（`greatest`） | db | 未実施 |
| R9 | 他 Ticket の message_id を渡すと拒否される | db | 未実施 |
| R10 | 同一 Ticket・Viewer が 1 行に保たれる | db | 未実施 |
| R11 | Guest は installation 単位で判定される | db | 未実施 |
| R12 | 認証済みは user_id 単位で判定される | db | 未実施 |
| R13 | 返信すると担当者の既読位置も進む | db | 未実施 |
| R14 | Ops 詳細を開くと運営未読が 0 になる | unit | 未実施 |

---

## 2. 既読化 API

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| M1 | 認証済みは JWT で本人確認される | db | 未実施 |
| M2 | body の userId を受け取らない | guard | 未実施 |
| M3 | Guest は `x-ticket-access-token` が必須 | guard | 未実施 |
| M4 | public_id だけでは既読化できない | db | 未実施 |
| M5 | 誤った Token で既読化できない | db | 未実施 |
| M6 | Token を Query・ログへ出さない | guard | 未実施 |
| M7 | **Thread 取得失敗時に既読化しない** | unit | 未実施 |
| M8 | 表示成功後に 1 回だけ既読化する | unit | 未実施 |
| M9 | 既読 API の失敗が閲覧を妨げない | unit | 未実施 |
| M10 | 未読 0 のときは既読 API を呼ばない | unit | 未実施 |

---

## 3. Outbox の作成

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| O1 | 返信 1 件につき Outbox 1 行 | db | 未実施 |
| O2 | **返信と同一 Transaction で作られる** | guard | 未実施 |
| O3 | 返信 RPC の中で Push を直接送っていない | guard | 未実施 |
| O4 | 二重送信（同一 client_message_id）で Outbox が増えない | db | 未実施 |
| O5 | `dedupe_key` が Ticket・Message・Channel から決まる | db | 未実施 |
| O6 | `dedupe_key` の unique 制約がある | guard | 未実施 |
| O7 | 認証済みは `channel = push` | db | 未実施 |
| O8 | Guest は `channel = email_pending` | db | 未実施 |
| O9 | Outbox に本文の列が無い | guard | 未実施 |
| O10 | Outbox に Push Token の列が無い | guard | 未実施 |
| O11 | Outbox に Guest Token の列が無い | guard | 未実施 |
| O12 | Outbox にメールの列が無い | guard | 未実施 |
| O13 | `error_code` が固定形式に限定される | guard | 未実施 |
| O14 | `notification_queued` イベントが入る | db | 未実施 |
| O15 | spam の Ticket には返信できない（Outbox も作られない） | db | 未実施 |

---

## 4. Worker

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| W1 | Secret 未設定で 500 | guard | 未実施 |
| W2 | Secret 不一致で 401 | guard | 未実施 |
| W3 | `pending` / `retry` だけを claim する | guard | 未実施 |
| W4 | `next_attempt_at` 未到来を claim しない | db | 未実施 |
| W5 | **`for update skip locked` を使う** | guard | 未実施 |
| W6 | claim で `attempt_count` が増える | db | 未実施 |
| W7 | 認証済みは `notification_jobs` へ投入される | db | 未実施 |
| W8 | Job の `notification_type` が `support_reply` | db | 未実施 |
| W9 | Job の `route` が `/support/tickets` 固定 | guard | 未実施 |
| W10 | Job の title / body に返信本文が入らない | guard | 未実施 |
| W11 | Job の `route_params` が空（Ticket ID を載せない） | guard | 未実施 |
| W12 | **Guest を `sent` にしない**（`skipped`） | guard | 未実施 |
| W13 | Guest の `error_code` が `GUEST_NOTIFICATION_UNAVAILABLE` | guard | 未実施 |
| W14 | Retry が 1 / 5 / 30 / 120 分 | db | 未実施 |
| W15 | 4 回で `failed` になる | db | 未実施 |
| W16 | 同じ dedupe_key の Job が二重に作られない | db | 未実施 |
| W17 | Worker が Push を直接送らない | guard | 未実施 |
| W18 | ログに Token・本文・User ID が出ない | guard | 未実施 |
| W19 | 1 件の失敗が他の行を止めない | unit | 未実施 |

---

## 5. notification_jobs / 通知設定

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| N1 | `notification_type` の CHECK に `support_reply` がある | guard | 未実施 |
| N2 | `support_reply_enabled` 列が追加されている | guard | 未実施 |
| N3 | 既定が ON | guard | 未実施 |
| N4 | `master_enabled = false` で skipped | db | 未実施 |
| N5 | `support_reply_enabled = false` で skipped | db | 未実施 |
| N6 | Token 無しで skipped | db | 未実施 |
| N7 | 無効 Token の処理が既存のまま | db | 未実施 |
| N8 | 既存 3 種別の挙動が変わらない | db | 未実施 |
| N9 | 通知設定に「サポートからの返信」がある | unit | 未実施 |
| N10 | Master OFF のとき無効表示になる | unit | 未実施 |

---

## 6. Flutter Push 受信

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| P1 | `support_reply` が Type allowlist にある | unit | 未実施 |
| P2 | `/support/tickets` が Route allowlist にある | unit | 未実施 |
| P3 | **任意 Ticket ID 付き Route を許可しない** | unit | 未実施 |
| P4 | 外部 URL を許可しない | unit | 未実施 |
| P5 | 未知の type を無視する | unit | 未実施 |
| P6 | Route allowlist が 5 件のまま（勝手に増えない） | unit | 未実施 |
| P7 | Foreground 受信で遷移できる | e2e | 未確認 |
| P8 | cold start のタップで遷移できる | e2e | 未確認 |

---

## 7. Flutter 未読 UI

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| F1 | 設定の「お問い合わせ」に未読 Badge が出る | unit | 未実施 |
| F2 | 未読 0 なら Badge を出さない | unit | 未実施 |
| F3 | **取得失敗時に 0 と断定せず Badge を出さない** | unit | 未実施 |
| F4 | 100 件以上で `99+` になる | unit | 未実施 |
| F5 | 読み上げラベルに件数が入る（色だけに頼らない） | unit | 未実施 |
| F6 | 一覧に Ticket ごとの未読 Badge が出る | unit | 未実施 |
| F7 | 詳細の表示成功後に既読化される | unit | 未実施 |
| F8 | 既読化後に一覧と Badge が更新される | unit | 未実施 |
| F9 | Foreground 復帰 + 60 秒経過で再取得する | unit | 未実施 |
| F10 | 60 秒未満なら再取得しない | unit | 未実施 |
| F11 | Guest Token が画面に出ない | guard | 未実施 |
| F12 | 返信後に既読化がやり直される | unit | 未実施 |

---

## 8. Ops UI

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| U1 | 一覧に未読件数が出る | unit | 未実施 |
| U2 | 一覧に通知状態が出る | unit | 未実施 |
| U3 | 「通知失敗のみ」で絞り込める | unit | 未実施 |
| U4 | 「Guestのみ」で絞り込める | unit | 未実施 |
| U5 | 詳細に利用者未読・運営未読が出る | unit | 未実施 |
| U6 | 詳細に最新の通知状態が出る | unit | 未実施 |
| U7 | Guest に「通知不可」と出る | unit | 未実施 |
| U8 | 通知状態を色だけでなく文字で示す | unit | 未実施 |
| U9 | **Push Token を表示しない** | guard | 未実施 |
| U10 | **Guest Token を表示しない** | guard | 未実施 |
| U11 | メール全文を表示しない | guard | 未実施 |
| U12 | Outbox テーブルを直接 SELECT しない | guard | 未実施 |
| U13 | エラーが固定文言 + コードのみ | unit | 未実施 |
| U14 | `ticket.read` が無いと `/tickets` が拒否される | unit | 未実施 |

---

## 9. RLS / 権限

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| S1 | 新テーブル 2 つにポリシーが無い | guard | 未実施 |
| S2 | `authenticated` から revoke されている | guard | 未実施 |
| S3 | `anon` へ grant していない | guard | 未実施 |
| S4 | 新関数がすべて `set search_path = public` | guard | 未実施 |
| S5 | 新関数がすべて `public, anon` から revoke | guard | 未実施 |
| S6 | Ops 用 RPC が Permission を内部で確認する | guard | 未実施 |
| S7 | AAL1 では Ops 用 RPC が 42501 | db | 未実施 |
| S8 | アプリ向け RPC が service_role のみ | guard | 未実施 |
| S9 | `billing` のカテゴリ範囲が通知集計にも効く | db | 未実施 |
| S10 | 0028 の `admin_audit_logs` を弱めていない | guard | 未実施 |

---

## 10. 監査

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| A1 | `ticket.notification_queued` が残る | db | 未実施 |
| A2 | 送信結果が `support_ticket_events` に残る | db | 未実施 |
| A3 | 監査ログに本文が入らない | guard | 未実施 |
| A4 | 監査ログにメールが入らない | guard | 未実施 |
| A5 | 監査ログに Token が入らない | guard | 未実施 |
| A6 | 利用者の既読化が監査ログに入らない | guard | 未実施 |
| A7 | retry のたびに履歴が増えない | db | 未実施 |

---

## 11. 今回追加・更新したテストコード

| ファイル | 変更内容 | 状態 |
| --- | --- | --- |
| `test/ticket_notification_guardrail_test.dart` | 新規追加（Outbox / Worker / Push / 未読） | **未実行** |
| `test/support_ticket_model_test.dart` | 未読・既読モデルの検証を追加 | **未実行** |
| `test/push_route_validator_test.dart` | `support_reply` / `/support/tickets` を追加 | **未実行** |
| `test/ui9_global_qa_test.dart` | Route allowlist の期待値を更新 | **未実行** |
| `ops/tests/ticketNotification.test.ts` | 新規追加（状態ラベル・スキーマ・画面検査） | **未実行** |
| `ops/tests/appMeta.test.ts` | migration 0033 に追随 | **未実行** |

**`ops/tests/` と `test/` の全件を実行して緑にするまで、OPS-3.1 は
検証済みとしない。**

---

## 12. 実環境確認（コードでは完了にできない）

| # | 項目 | 状態 |
| --- | --- | --- |
| E1 | `0033` の本番 / ステージング適用 | **未実施** |
| E2 | `process-support-ticket-notifications` のデプロイ | **未実施** |
| E3 | `mark-support-ticket-read` のデプロイ | **未実施** |
| E4 | `get-support-unread-summary` のデプロイ | **未実施** |
| E5 | `list-my-support-tickets` / `get-support-ticket-thread` の再デプロイ | **未実施** |
| E6 | `send-notification-jobs` の再デプロイ | **未実施** |
| E7 | `SUPPORT_NOTIFICATION_CRON_TOKEN` の設定 | **未実施** |
| E8 | Cron の稼働 | **未実施** |
| E9 | FCM / APNs の実配信 | **未確認** |
| E10 | 実端末での `support_reply` 受信と遷移 | **未確認** |
| E11 | Guest へのメール通知 | **未実装** |
