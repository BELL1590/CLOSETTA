# CLOSETTA 問い合わせ通知 運用手順（OPS-3.1）

作成: Phase OPS-3.1

> **Guest へのメール通知は未実装。**
> **Push はコード実装のみで実配信未確認。**
> **Supabase 本番反映・Cron 設定は未実施。**
> コード実装完了と本番利用可能を混同しないこと。

このファイルに **Secret・Push Token・Guest Token・実メールアドレスを
書かないこと。**

---

## 1. 返信すると何が起きるか

1. Ops で返信を送る（`ticket.reply` + AAL2）
2. 同じ Transaction の中で
   - 返信 Message が入る
   - 履歴（`admin_replied`）が入る
   - **通知 Outbox が 1 行できる**（`pending`）
   - Ticket が `waiting_for_user` になる
   - 監査ログ（`ticket.replied` / `ticket.notification_queued`）が入る
3. ここでは **まだ通知は送っていない**
4. 別の Worker（Cron）が Outbox を拾い、アプリ通知の Job を作る
5. 既存の `send-notification-jobs` が FCM へ送る

**通知に失敗しても返信そのものは失敗しない。** 返信は既に COMMIT 済み。

---

## 2. 画面で見える通知状態

一覧の「通知」列・詳細の「未読・通知」カードに出る。

### Outbox の状態（返信 → Push送信キューへの登録まで）

| 表示 | 意味 | やること |
| --- | --- | --- |
| 通知待ち | Outbox にあるが Worker がまだ拾っていない | 数分待つ |
| 処理中 | Worker が処理中 | 待つ |
| **Pushキュー投入済み** | Push送信キュー（`notification_jobs`）へ登録できた | なし |
| 再試行待ち | 一時的に失敗。時間をおいて自動再試行 | 待つ |
| Push登録失敗 | 4 回試して失敗 | 下の「失敗したとき」へ |
| 通知対象外 | 通知経路が無い（主に Guest） | メール等で個別に案内 |
| Guest（通知不可） | 未ログインの問い合わせ | 同上 |

### Push送信ジョブの状態（キュー → FCM）

| 表示 | 意味 |
| --- | --- |
| 送信待ち | まだ送信していない |
| 送信中 | 送信処理中 |
| **FCM受付済み** | FCM が受け付けた |
| 送信対象外 | 通知 OFF・有効な Token 無しなどで送らなかった |
| 送信失敗 | 送信に失敗した |
| 再試行待ち | 一時的な失敗。自動で再試行する |

### 用語について（Phase OPS-4 §1 の補正）

Outbox の `sent` は **「Push送信キューへ登録できた」まで**を意味する。
Push Job の `sent` も **「FCM が受け付けた」まで**である。

**どちらも端末に通知が表示されたことは保証しない。**
そのため画面では「通知済み」「端末送信済み」「配信完了」とは表示せず、
「Pushキュー投入済み」「FCM受付済み」と表示する。
端末側の通知 OFF・Token 無効・OS 側の制限がありうる。

---

## 3. Guest の扱い

未ログインで作られた問い合わせには **通知経路が無い**。

- Outbox は `channel = email_pending` で作られる
- Worker が `skipped` + `GUEST_NOTIFICATION_UNAVAILABLE` にする
- **絶対に `sent` にしない**（送ったことにしない）

メール通知は後続 Phase。現状、Guest は自分でアプリの
「お問い合わせ履歴」を開いて確認する必要がある。
返信文の冒頭でその旨を案内すること。

---

## 4. 失敗したとき

1. 詳細の「未読・通知」でエラー内容を確認する
2. `通知の登録に失敗しました` が続く場合は Worker と DB の状態を確認する
3. **手動再通知ボタンは用意していない**（今回の範囲外）。
   どうしても知らせる必要があるときは、返信を 1 通追加すると
   新しい Outbox 行が作られる

Outbox を直接 UPDATE して `pending` に戻す運用は行わない。

---

## 5. 未読の考え方

| 誰の未読 | 数える対象 |
| --- | --- |
| 利用者 | 運営からの返信のうち、利用者が最後に読んだ時刻より後のもの |
| 運営 | 利用者からの返信のうち、担当者が最後に読んだ時刻より後のもの |

- **内部メモは未読に入らない**
- 運営側の既読化は「詳細を開いて会話の取得に成功したとき」
- 返信を送ると、その担当者の既読位置も一緒に進む
- 既読位置は巻き戻らない

利用者側の既読化はアプリが「会話の表示に成功した後」に行う。
一覧を開いただけでは既読にならない。

---

## 6. Cron（本番設定は未実施）

| 項目 | 値 |
| --- | --- |
| Function | `process-support-ticket-notifications` |
| 認証 | Verify JWT OFF + `x-support-notification-token` |
| Secret 名 | `SUPPORT_NOTIFICATION_CRON_TOKEN` |
| 推奨間隔 | 1〜5 分 |
| 1 回の上限 | 既定 50 件 / 最大 200 件 |

Secret が未設定なら 500、不一致なら 401 を返す。
**Secret 値をこのファイルや Git へ書かないこと。**

既存の `send-notification-jobs` の Cron も別途必要
（これが動かないと Job が FCM へ渡らない）。

---

## 7. 通知設定との関係

利用者側の通知設定に「サポートからの返信」がある（既定 ON）。

送信されるのは次を**すべて**満たすときだけ:

```text
有効な Push Token がある
master_enabled = true
support_reply_enabled = true
```

いずれかを満たさない Job は既存どおり `skipped`（`disabled` / `no_token`）
になる。Outbox 側は Job を作れた時点で `sent` になるため、
**Outbox の `sent` と実際の受信は別物**である。

---

## 8. Push の中身

```text
type : support_reply
title: CLOSETTAサポートから返信があります
body : お問い合わせへの返信をご確認ください
route: /support/tickets   ← 固定
```

**載せないもの**: 受付番号 / 件名 / 返信本文 / Ticket ID / User ID。
Ticket ID 付きの Deep Link は作らない（通知から個別の問い合わせを
直接開く導線は用意しない）。

---

## 9. やらないこと

- 手動再通知ボタン
- Push 本文への返信内容の掲載
- 任意 Ticket への Deep Link
- Guest へのメール送信
- 通知の一括再送・一括キャンセル

---

## 10. 未確認（コードでは完了にできない）

- `0033` の本番適用
- `process-support-ticket-notifications` のデプロイ
- `SUPPORT_NOTIFICATION_CRON_TOKEN` の設定と Cron 稼働
- FCM / APNs の実配信
- 実端末での `support_reply` 受信と遷移
- Guest へのメール通知（**未実装**）
