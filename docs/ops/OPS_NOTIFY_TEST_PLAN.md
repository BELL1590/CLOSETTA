# CLOSETTA OPS-NOTIFY テスト計画（今回未実施）

作成: Phase OPS-NOTIFY
状態: **全項目 未実施**

Phase OPS-NOTIFY はユーザー指示により **自動テストの追加・実行を後回し**にした。
実施したのは `npm run typecheck` / `npm run lint` / `npm run build` /
`flutter analyze` の 4 つだけである。

このファイルは、後続の **OPS-NOTIFY-TEST** でまとめて実施する項目の一覧である。
チェックが付いていない項目は「未検証」であり、**本番配信の判断材料にしない**。

凡例:

- 種別 `unit` = Vitest（`ops/tests/`）
- 種別 `guard` = ソース検査（`test/*_guardrail_test.dart` / `ops/tests/*.test.ts`）
- 種別 `db` = 実 Supabase（ステージング）での SQL / RPC 実行
- 種別 `e2e` = 実端末・実配信

---

## 1. Permission / AAL2

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| P1 | 非 Admin が `/notifications` を開くと `/unauthorized` | unit | 未実施 |
| P2 | 非 Admin の Edge Function 呼び出しが 403 | db | 未実施 |
| P3 | `is_active = false` の Admin が 403 | db | 未実施 |
| P4 | AAL1 セッションで `has_admin_permission` が false | db | 未実施 |
| P5 | AAL1 で dryRun / テスト送信 / 本送信 / キャンセルがすべて 403 | db | 未実施 |
| P6 | `notification.read` なしで履歴・詳細が取得できない（RLS） | db | 未実施 |
| P7 | `notification.preview` なしで dryRun が 403 | db | 未実施 |
| P8 | `notification.preview` なしでテスト送信が 403 | db | 未実施 |
| P9 | `notification.send` なしで本送信が 403 | db | 未実施 |
| P10 | `notification.send` なしでキャンセルが 403 | db | 未実施 |
| P11 | `support` ロールで本送信ボタンが表示されない（UI Guard） | unit | 未実施 |
| P12 | UI Guard を迂回しても Edge Function が 403 を返す | db | 未実施 |
| P13 | `readonly` ロールで履歴は見えるが配信できない | db | 未実施 |

---

## 2. 冪等 / 二重送信防止

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| I1 | 同一 `idempotencyKey` の 2 回目が `duplicate: true` で既存を返す | db | 未実施 |
| I2 | 同一 `idempotencyKey` で `notification_jobs` が二重に作られない | db | 未実施 |
| I3 | 確認ダイアログの実行ボタン二重クリックで 1 件しか作られない | unit | 未実施 |
| I4 | タイムアウト後の再実行で二重配信されない | db | 未実施 |
| I5 | 同時実行（unique 違反）でも既存 Broadcast を返す | db | 未実施 |
| I6 | `dedupe_key`（`broadcast:<id>:<uid>`）が重複しない | db | 未実施 |

---

## 3. 予約配信

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| S1 | `claim_notification_jobs()` が未来の `scheduled_for` を claim しない | db | 未実施 |
| S2 | 予定時刻を過ぎた Job が claim される | db | 未実施 |
| S3 | `cancelled` の Job が claim されない | db | 未実施 |
| S4 | 90 日超の `scheduledFor` が 400（`INVALID_SCHEDULE`） | db | 未実施 |
| S5 | 過去 5 分より古い `scheduledFor` が 400 | db | 未実施 |
| S6 | 過去 5 分以内の `scheduledFor` は即時扱いになる | db | 未実施 |
| S7 | `scheduledFor` が null / 空で即時扱いになる | db | 未実施 |
| S8 | UI の日時入力が管理者ローカル時刻 → UTC で保存される | unit | 未実施 |
| S9 | `notification_jobs.scheduled_for` が Broadcast と同じ日時になる | db | 未実施 |
| S10 | 一覧・詳細の予約日時がローカル時刻で表示される | unit | 未実施 |
| S11 | CHECK 制約（`scheduled_for <= created_at + 90 days`）が効く | db | 未実施 |

---

## 4. 配信対象（Audience）

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| A1 | `plan = free` で Free ユーザーだけが対象 | db | 未実施 |
| A2 | `plan = premium` で Premium ユーザーだけが対象 | db | 未実施 |
| A3 | `platform = android` で Android 端末だけが対象 | db | 未実施 |
| A4 | `platform = ios` で iOS 端末だけが対象 | db | 未実施 |
| A5 | `appVersion` 完全一致で対象が絞られる | db | 未実施 |
| A6 | `master_enabled = false` のユーザーが除外される | db | 未実施 |
| A7 | `announcement_enabled = false` のユーザーが除外される | db | 未実施 |
| A8 | `invalidated_at` が入った Token が除外される | db | 未実施 |
| A9 | 複数端末を持つユーザーが `targetUserCount` で 1、端末数で N | db | 未実施 |
| A10 | 同一ユーザーの Android + iOS で、条件に合う端末だけへ送られる | db | 未実施 |
| A11 | `send-notification-jobs` が `route_params` の条件で端末を絞る | db | 未実施 |
| A12 | 未知のキーを含む `audience` が 400（`INVALID_AUDIENCE`） | db | 未実施 |
| A13 | `plan` / `platform` の allowlist 外の値が 400 | db | 未実施 |
| A14 | 不正な `appVersion`（記号・21文字以上）が 400 | db | 未実施 |
| A15 | `audience_config` の CHECK 制約が未知キーを拒否する | db | 未実施 |
| A16 | dryRun と本送信で対象件数が一致する | db | 未実施 |

---

## 5. 配信・送信ワーカー

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| D1 | 正常配信で `sent_count` が加算される | e2e | 未実施 |
| D2 | FCM 429 で `retry` になり backoff が入る | db | 未実施 |
| D3 | FCM 5xx で `retry` になる | db | 未実施 |
| D4 | OAuth 失敗で `retry`（`oauth_failed`）になる | db | 未実施 |
| D5 | `UNREGISTERED` の Token が自動で無効化される | db | 未実施 |
| D6 | `INVALID_ARGUMENT` の Token が自動で無効化される | db | 未実施 |
| D7 | 最大 5 回で `failed` になる | db | 未実施 |
| D8 | 2 時間超遅延の Job が `skipped`（`stale`）になる | db | 未実施 |
| D9 | 一部成功で `partially_failed` になる | db | 未実施 |
| D10 | 送信直前に通知 OFF にされた場合 `skipped`（`disabled`） | db | 未実施 |
| D11 | 有効 Token が 0 件で `skipped`（`no_token`） | db | 未実施 |
| D12 | `increment_broadcast_counters` の加算が正しい | db | 未実施 |
| D13 | FCM 未設定で Cron が 500 を返し Job を壊さない | db | 未実施 |

---

## 6. キャンセル

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| C1 | `queued` の Job だけが `cancelled` になる | db | 未実施 |
| C2 | `retry` の Job も `cancelled` になる | db | 未実施 |
| C3 | `sending` / `sent` の Job が変更されない | db | 未実施 |
| C4 | Broadcast が `cancelled` になり `cancelled_at` / `cancelled_by` が入る | db | 未実施 |
| C5 | 一部送信済みの場合に「一部配信後に停止」と表示される | unit | 未実施 |
| C6 | allowlist 外の `reasonCode` が 400 | db | 未実施 |
| C7 | 自由文の理由を送っても保存されない | db | 未実施 |
| C8 | `completed` / `cancelled` の Broadcast が 409（`NOT_CANCELLABLE`） | db | 未実施 |
| C9 | 存在しない Broadcast ID が 404 | db | 未実施 |
| C10 | キャンセル後、Cron が Job を claim しない | db | 未実施 |

---

## 7. UI

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| U1 | dryRun 前は本配信ボタンが無効 | unit | 未実施 |
| U2 | テスト送信前は本配信ボタンが無効 | unit | 未実施 |
| U3 | 対象 0 件では本配信ボタンが無効 | unit | 未実施 |
| U4 | タイトルを変更すると dryRun 完了状態がリセットされる | unit | 未実施 |
| U5 | 本文を変更すると テスト送信完了状態がリセットされる | unit | 未実施 |
| U6 | 配信対象を変更すると両方リセットされる | unit | 未実施 |
| U7 | 配信日時を変更すると両方リセットされる | unit | 未実施 |
| U8 | 「配信」と入力しないと実行ボタンが無効 | unit | 未実施 |
| U9 | 実行中は二重押下できない | unit | 未実施 |
| U10 | ダイアログ表示中に多重実行できない | unit | 未実施 |
| U11 | 文字数カウントがタイトル / 本文に表示される | unit | 未実施 |
| U12 | 入力エラーが該当入力欄の近くに表示される | unit | 未実施 |
| U13 | dryRun 結果が `aria-live` で通知される | unit | 未実施 |
| U14 | エラー表示に例外全文・SQL・応答本文が出ない | unit | 未実施 |
| U15 | 概要の取得失敗時に 0 ではなく取得失敗が表示される | unit | 未実施 |
| U16 | 一覧に本文が全文表示されない | unit | 未実施 |
| U17 | 詳細に Push Token / User ID 一覧が表示されない | unit | 未実施 |
| U18 | 履歴のページネーションが動く | unit | 未実施 |
| U19 | 状態バッジが色だけでなく文字でも判別できる | unit | 未実施 |
| U20 | 1024px でも横スクロールせず操作できる | unit | 未実施 |
| U21 | キーボードだけで新規配信を完了できる | e2e | 未実施 |
| U22 | Nav の通知センターから「未実装」バッジが消えている | unit | 未実施 |

---

## 8. ガードレール（ソース検査）

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| G1 | `claim_notification_jobs` に `scheduled_for <= now()` がある | guard | 未実施 |
| G2 | `notification_jobs` の status CHECK に `cancelled` がある | guard | 未実施 |
| G3 | `notification_broadcasts` に INSERT/UPDATE/DELETE ポリシーがない | guard | 未実施 |
| G4 | Edge Function 3 種が `has_admin_permission` を呼んでいる | guard | 未実施 |
| G5 | dryRun が `notification.preview`、本送信が `notification.send` | guard | 未実施 |
| G6 | Deep Link が allowlist のみで `http` / `https` を受け付けない | guard | 未実施 |
| G7 | 監査ログに title / body / token を渡していない | guard | 未実施 |
| G8 | `ops/` に `service_role` / FCM 秘密情報がない | guard | 未実施 |
| G9 | ビルド成果物に Secret が含まれない | guard | 未実施 |
| G10 | 既存の冪等キー・Rate Limit・Retry が残っている | guard | 未実施 |

---

## 9. 既存テストの更新（OPS-NOTIFY で影響したもの）

Phase OPS-NOTIFY では実装に合わせて既存テストの記述を更新したが、
**実行して確認していない**。OPS-NOTIFY-TEST で最初に流すこと。

| ファイル | 変更内容 | 状態 |
| --- | --- | --- |
| `ops/tests/appMeta.test.ts` | `notifications` を available 側へ移動 | **未実行** |
| `ops/tests/dashboard.test.tsx` | migration 番号を定数参照へ / OPS-NOTIFY の未実装表示を削除 | **未実行** |
| `test/admin_broadcast_guardrail_test.dart` | 変更なし（`admin_users` 再確認と `ROUTE_ALLOWLIST` を実装側で維持） | **未実行** |
| `test/admin_test_push_guardrail_test.dart` | 変更なし（同上） | **未実行** |
| `test/ops_admin_rbac_guardrail_test.dart` | OPS-MIGRATE-ADMIN で「Flutter 管理画面を撤去している」検査へ差し替え | **未実行** |

さらに、`ops/tests/` と `test/` の全件（OPS-1 時点で ops 120 件 / Flutter 1077 件）を
**再実行して緑であることを確認するまで、OPS-NOTIFY は検証済みとしない。**

---

## 10. 実環境確認（コードでは完了にできない）

| # | 項目 | 状態 |
| --- | --- | --- |
| E1 | `0029` の本番 / ステージング適用 | **未実施** |
| E2 | `enqueue-admin-broadcast-notification` の再デプロイ | **未実施** |
| E3 | `send-admin-test-notification` の再デプロイ | **未実施** |
| E4 | `cancel-admin-broadcast-notification` の新規デプロイ | **未実施** |
| E5 | `send-notification-jobs` の再デプロイ | **未実施** |
| E6 | FCM / APNs 本番設定 | **未確認** |
| E7 | Cron（pg_cron + pg_net）の稼働 | **未確認** |
| E8 | 実端末での Push 受信・通知タップの Deep Link | **未確認** |
| E9 | 予約配信が予定時刻に送信されること | **未確認** |
| E10 | Cloudflare Access | **未実施** |

---

## 11. 監査で見つかった要確認事項

| # | 内容 | 対応 |
| --- | --- | --- |
| N1 | Flutter の `kPushTypeAllowlist` に `admin_broadcast` が無く、フォアグラウンド受信と cold start のタップで一斉配信が無視されていた | **Phase OPS-MIGRATE-ADMIN で解消**。`admin_broadcast` を type allowlist へ追加した（route allowlist は変更なし）。実端末での受信確認は **未実施** |
| N2 | 既存 Edge Functions の CORS が `*` のまま | §13 の方針どおり今回は変更しない。Origin 制限は Security Hardening Phase へ |
