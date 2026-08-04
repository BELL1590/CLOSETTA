# CLOSETTA Ops 通知センター 運用手順

作成: Phase OPS-NOTIFY
対象画面: CLOSETTA Ops `/notifications`

このファイルに **Secret（Supabase key / FCM Service Account / APNs Key /
Cron Token / 実ユーザーのメールや Push Token）を書かないこと。**

---

## 0. 前提

| 前提 | 状態 |
| --- | --- |
| `0029_ops_notification_center.sql` / `0030_remove_flutter_admin_fallback.sql` の本番適用 | **未実施** |
| Edge Function 3 種の本番デプロイ | **未実施** |
| FCM / APNs の本番設定 | **未確認** |
| `send-notification-jobs` の Cron 稼働 | **未確認** |
| 実端末での Push 受信 | **未確認** |

上記が揃うまで、Ops から配信を実行しない。

必要な権限（`admin_users.role` に紐づく Permission）:

| 操作 | 必要 Permission |
| --- | --- |
| 概要・履歴・詳細の閲覧 | `notification.read` |
| 対象件数の確認（dryRun）・自分へテスト送信 | `notification.preview` |
| 本配信・キャンセル | `notification.send` |

いずれも **AAL2（TOTP MFA 済みセッション）が必須**。UI ではなく
`has_admin_permission()` が Edge Function 側で判定する。

---

## 1. 配信手順（本番配信の必須フロー）

Ops はこの順番を強制する。途中で内容・対象・日時を変更すると、
dryRun とテスト送信の完了状態がリセットされ、本配信ボタンは再び無効になる。

```text
1. 内容を入力（タイトル / 本文 / 遷移先）
2. 配信対象を選ぶ（プラン / OS / アプリバージョン）
3. 配信日時を決める（今すぐ / 日時指定）
4. 「対象件数を確認」（dryRun）
5. 「自分へテスト送信」
6. 「配信内容を確認する」→ 最終確認ダイアログ
7. 「配信」と入力して実行
8. 自動で配信詳細へ遷移するので状態を確認
```

### 1.1 内容

| 項目 | 制限 |
| --- | --- |
| タイトル | 必須・60文字以内 |
| 本文 | 必須・200文字以内 |
| 遷移先 | プリセットのみ（遷移しない / ホーム / クローゼット / 着用記録 / 設定） |

**外部URL・任意のURL・商品リンクは指定できない。** プリセット以外は
Edge Function 側で 400 になる。

### 1.2 配信対象

| 項目 | 選択肢 |
| --- | --- |
| プラン | すべて / Free / Premium |
| OS | すべて / Android / iOS |
| アプリバージョン | すべて / 完全一致（英数字と `. _ + -` のみ・20文字以内） |

上記に加えて、次の条件は常に適用される（外せない）。

- Push Token が有効（無効化されていない）
- 通知設定の `master_enabled` が ON
- 通知設定の `announcement_enabled`（運営お知らせ）が ON

### 1.3 配信日時

- 空欄 = 今すぐ
- 日時指定 = 予約配信（管理者のブラウザのローカル時刻で入力・内部で UTC 換算）
- 過去日時は指定できない
- 最大 90 日先まで

予約配信の Job は `scheduled_for` に到達するまで送信ワーカーに拾われない
（`claim_notification_jobs()` の `scheduled_for <= now()`）。

---

## 2. テスト送信

`/notifications/new` の「自分へテスト送信」を使う。

- 送信先は **ログイン中の管理者本人の有効な端末のみ**。他の利用者には届かない。
- 対象端末数・成功数・失敗数だけが表示される。Push Token は表示されない。
- 対象端末数が 0 の場合:

  > CLOSETTAアプリへ同じアカウントでログインし、通知を許可した端末が必要です。

  管理者アカウントで実機にログインし、通知権限を許可してから再実行する。

レート制限: 10 秒に 1 回 / 1 時間 30 回。

---

## 3. dryRun（対象件数の確認）

実送信と同じ内容・同じ対象条件で件数だけを数える（**送信はしない**）。

表示される件数:

| 項目 | 意味 |
| --- | --- |
| 対象ユーザー数 | 実際に Job が作られるユーザー数（重複なし） |
| 対象端末数 | 送信対象になる端末数 |
| 通知OFFで除外 | 通知設定が OFF のため外れた端末数 |
| 無効Tokenで除外 | 無効化済み Token の総数 |
| 条件不一致で除外 | OS / アプリバージョン条件に合わなかった端末数 |

User ID・メール・Push Token の一覧は表示されない（取得もしない）。
**対象ユーザー数が 0 の場合は本配信できない。**

---

## 4. 即時配信

1. dryRun とテスト送信を完了させる
2. 「配信内容を確認する」
3. 最終確認ダイアログで内容・対象・件数・日時を読む
4. 「配信」と入力して実行

実行すると `notification_broadcasts` に 1 行作られ、対象ユーザー分の
`notification_jobs` が `queued` で投入される。実際の送信は Cron
（`send-notification-jobs`）が行う。**Ops のブラウザから FCM は呼ばない。**

レート制限: 5 分に 1 回 / 1 日 10 回。

冪等キーは確認ダイアログを開いた時点で 1 回だけ発行される。同じキーで
再送しても二重配信されず、既存の配信が返る。

---

## 5. 予約配信

即時配信と同じ手順で、配信日時に未来の日時を入れる。

- 一覧・詳細の「配信予定」に予約日時が出る（管理者のローカル時刻）
- 状態は最初 `送信待ち`
- 予定時刻に到達すると Cron が拾って送信する
- 予定時刻より前に停止したい場合はキャンセルする（§6）

---

## 6. キャンセル

配信詳細（`/notifications/:broadcastId`）から実行する。

表示条件:

- `notification.send` を持っている
- 状態が `送信待ち` または `処理中`
- まだキャンセルされていない

理由はプリセットから選ぶ（自由文は入力できない）。

```text
運用判断による中止 / 内容の誤り / 配信対象の誤り / 配信日時の変更
```

処理内容:

- 未送信 Job（`queued` / `retry`）だけを `cancelled` にする
- `sending` / `sent` は変更しない
- Broadcast を `cancelled` にし、`cancelled_at` / `cancelled_by` /
  `completed_at` を保存する

**送信済みの Push は取り消せない。** 一部が送信済みだった場合、詳細画面に
「一部配信後に停止しました」と表示される。

---

## 7. 配信失敗時

配信詳細の件数と、Ops の監査ログ（`/audit`）で状況を確認する。

| 症状 | 確認すること |
| --- | --- |
| 成功 0 / 失敗が多い | FCM の設定（Project ID / Service Account）と Cron のログ |
| すべてスキップ | 対象ユーザーの通知設定が OFF になっていないか |
| 状態が `送信待ち` のまま進まない | Cron（`send-notification-jobs`）が動いているか |
| 一部失敗（`partially_failed`） | 一時エラーはリトライ済み。無効 Token は自動で無効化される |

再送する場合は、**同じ内容で新しい配信を作る**（冪等キーが変わる）。
同じ冪等キーでの再実行は二重配信にならないが、新しい送信も行われない。

送信ワーカー側の既存の安全策（そのまま維持）:

- 一時エラー（429 / 5xx / OAuth 失敗）は 1分 → 5分 → 15分 → 60分 で最大 5 回リトライ
- `UNREGISTERED` / `INVALID_ARGUMENT` の Token は自動で無効化
- 予定時刻から 2 時間超過した Job は送らずに `skipped`

---

## 8. 誤配信時

1. **まずキャンセルする**（未送信分だけでも止める）
2. 送信済み分は取り消せない。取り消し目的の追い通知を安易に送らない
   （二重に通知が届き、状況が悪化する）
3. 監査ログ（`/audit`）で `notification.broadcast_queued` を確認し、
   誰が・いつ・どの条件で送ったかを記録として残す
4. 影響範囲（対象ユーザー数・端末数）は配信詳細から確認できる
5. 訂正の告知が必要なら、運用責任者の承認を得てから新規配信として作る

---

## 9. FCM 未設定時

`FIREBASE_PROJECT_ID` / Service Account が Supabase Secrets に無い場合:

- テスト送信は「対象端末数 = N / 成功 0 / 失敗 N」になる
- 一斉配信は Queue には入るが、Cron 側が `fcm_not_configured` で 500 を返す

この状態で本配信しない。Supabase の Secrets を設定してから、
必ずテスト送信で疎通を確認する。**Secret の値をこの文書やチャットへ貼らない。**

---

## 10. Queue 停止時

`notification_jobs` が `queued` のまま溜まっている場合:

1. Cron（pg_cron + pg_net → `send-notification-jobs`）が動いているか
2. `NOTIFICATION_CRON_TOKEN` が設定されているか（未設定なら 500）
3. 予約配信の場合、`scheduled_for` が未来ではないか（正常動作）
4. Ops の概要に出る「送信待ち」「うち予約分」で切り分ける

復旧後は Cron が自動で処理する。Job を手で書き換えない
（`notification_jobs` はブラウザから変更できない設計）。

---

## 11. 監査ログの確認

`/audit` で以下の Action を確認できる（`audit.read` が必要）。

| Action | 記録される操作 |
| --- | --- |
| `notification.test_send` | 自分へのテスト送信 |
| `notification.broadcast_preview` | dryRun |
| `notification.broadcast_queued` | 本配信のキュー投入 |
| `notification.broadcast_cancelled` | キャンセル |

記録される内容は **件数・対象種別・遷移先プリセット・即時/予約** のみ。

保存されないもの:

```text
Push Token / JWT / メールアドレス / タイトル全文 / 本文全文 /
対象User ID一覧 / FCM応答全文 / Service Account 情報
```

actor（誰が）と AAL は DB 側が `auth.uid()` と JWT から決めるため、
クライアントから詐称できない。

---

## 12. やらないこと

- Ops から `notification_jobs` / `device_push_tokens` を直接編集する
- Push Token を人が見る・コピーする
- 遷移先に外部URLを入れる
- 実ユーザーのメールアドレスを配信条件に使う
- Secret を Docs・Issue・チャットへ貼る
