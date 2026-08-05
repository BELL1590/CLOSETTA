# CLOSETTA 問い合わせ通知 データモデル（OPS-3.1）

作成: Phase OPS-3.1
関連 migration: `supabase/migrations/0033_support_ticket_notifications.sql`

> **Guest へのメール通知は未実装。**
> **Push はコード実装のみで実配信未確認。**
> **Supabase 本番反映・Cron 設定は未実施。**
> コード実装完了と本番利用可能を混同しないこと。

---

## 0. 全体像

```text
[Ops /tickets/:id]  返信
   │  post_ops_ticket_reply（1 Transaction）
   ▼
 messages INSERT → events INSERT →
 support_ticket_notification_outbox INSERT →
 Ticket 状態・SLA 更新 → Audit → COMMIT
   │
   │  （ここでは通知を送らない）
   ▼
process-support-ticket-notifications（Cron・Secret Header）
   │  claim（for update skip locked）
   ├─ 認証済み → notification_jobs へ support_reply を INSERT
   │                 route = /support/tickets（固定）
   └─ Guest    → skipped（GUEST_NOTIFICATION_UNAVAILABLE）
   ▼
send-notification-jobs（既存）→ FCM
   ▼
[Flutter]  type = support_reply → /support/tickets へ遷移
```

---

## 1. support_ticket_read_states

未読の基準になる「どこまで読んだか」。

| 列 | 意味 |
| --- | --- |
| `ticket_id` | 対象チケット |
| `viewer_type` | `user` / `guest` / `admin` |
| `viewer_user_id` | `user` / `admin` は必須（CHECK） |
| `viewer_installation_id` | `guest` は必須（CHECK） |
| `last_read_message_id` | 既読位置（同一 Ticket の Message のみ許可） |
| `last_read_at` | 未読判定の基準時刻。**巻き戻さない**（`greatest`） |

同一 Ticket・同一 Viewer は 1 行（部分 unique index 2 本）。

- `support_ticket_read_states_user_key`: `(ticket_id, viewer_type, viewer_user_id)`
- `support_ticket_read_states_guest_key`: `(ticket_id, viewer_installation_id) where viewer_type = 'guest'`

---

## 2. support_ticket_notification_outbox

| 列 | 意味 |
| --- | --- |
| `ticket_id` / `message_id` | どの返信についての通知か |
| `recipient_user_id` | 認証済み利用者のみ。Guest は null（CHECK） |
| `recipient_kind` | `authenticated_user` / `guest` |
| `channel` | `push` / `email_pending` / `none` |
| `notification_type` | `support_reply` のみ |
| `dedupe_key` | **unique**。`support_reply:<ticket>:<message>:<channel>` |
| `status` | `pending` / `processing` / `sent` / `retry` / `failed` / `skipped` / `cancelled` |
| `attempt_count` / `next_attempt_at` | Retry 管理 |
| `claimed_at` / `sent_at` / `failed_at` / `skipped_at` | 履歴 |
| `error_code` | `^[A-Z][A-Z0-9_]{0,39}$` の**短い固定コードのみ**（CHECK） |

**保存しないもの（設計上、列そのものが無い）**

```text
返信本文 / Push Token / Guest Token / JWT / メールアドレス / 件名
```

---

## 3. 未読判定

```text
利用者未読 = sender_type = 'admin' かつ created_at > last_read_at
運営未読   = sender_type = 'user'  かつ created_at > last_read_at
```

`support_ticket_unread_count(ticket_id, viewer_type, user_id, installation_id)`
が一元的に計算する。

- **内部メモは `support_ticket_internal_notes` にあるため、そもそも入らない**
- `is_visible_to_user = false` の Message も入らない
- read state が無いときは `epoch` を基準にする（＝全件未読）

---

## 4. 既存テーブルの拡張

| 対象 | 変更 |
| --- | --- |
| `notification_settings` | `support_reply_enabled boolean not null default true` を追加 |
| `notification_jobs` | `notification_type` の CHECK に `support_reply` を追加 |
| `support_ticket_events` | `event_type` に `notification_queued` / `notification_sent` / `notification_failed` / `notification_skipped` を追加 |

既存の列・ポリシー・関数は削除も緩和もしていない。

---

## 5. RLS

| テーブル | SELECT | INSERT / UPDATE / DELETE |
| --- | --- | --- |
| `support_ticket_read_states` | **ポリシーなし** | ポリシーなし |
| `support_ticket_notification_outbox` | **ポリシーなし** | ポリシーなし |

どちらも `public, anon, authenticated` から `revoke all`。
`service_role` にだけ `select, insert, update` を与える。

**Ops はテーブルを直接読まず、集計 RPC 経由でのみ状態を見る。**

---

## 6. RPC 一覧

### 未読・既読（アプリ向け・service_role のみ）

| RPC | 用途 |
| --- | --- |
| `support_ticket_unread_count(...)` | 未読件数の共通計算 |
| `support_ticket_apply_read_state(...)` | 既読位置の更新（巻き戻さない） |
| `support_ticket_assert_viewer(...)` | 本人 / Guest Token の確認 |
| `mark_support_ticket_read(...)` | 既読化（Thread 表示成功後に呼ぶ） |
| `get_user_support_unread_summary(user_id)` | 認証済みの未読サマリ |
| `get_guest_ticket_unread_count(public_id, token_hash)` | Guest 1 件分 |

### Outbox

| RPC | 用途 | 実行者 |
| --- | --- | --- |
| `support_notification_dedupe_key(...)` | dedupe_key の決定 | - |
| `enqueue_support_reply_notification(ticket, message_id)` | Outbox 作成 | service_role |
| `claim_support_ticket_notification_outbox(limit)` | `for update skip locked` | service_role |
| `support_notification_backoff_minutes(attempt)` | 1 / 5 / 30 / 120 分 | service_role |
| `complete_support_ticket_notification(id, outcome, error_code)` | 結果確定 | service_role |
| `enqueue_support_reply_push_job(id)` | `notification_jobs` へ投入 | service_role |

### Ops（authenticated へ grant・内部で Permission を確認）

| RPC | 必要 Permission |
| --- | --- |
| `get_ops_ticket_notification_states(ticket_ids)` | `ticket.read` |
| `get_ops_ticket_notification_detail(ticket_id)` | `ticket.read` |
| `get_ops_notification_outbox_summary()` | `ticket.read` |
| `mark_ops_ticket_read(ticket_id)` | `ticket.read` |

すべて `set search_path = public`・`public, anon` から revoke。

---

## 7. Retry

| 試行 | 次回まで |
| --- | --- |
| 1 回目失敗 | 1 分 |
| 2 回目失敗 | 5 分 |
| 3 回目失敗 | 30 分 |
| 4 回目以降 | 2 時間（上限 4 回で `failed`） |

`complete_support_ticket_notification` が `retry` / `failed` を決める。
**エラー全文は保存しない**（固定コードのみ）。

---

## 8. 冪等

| 段階 | 仕組み |
| --- | --- |
| Outbox 作成 | `dedupe_key` unique + `on conflict do nothing` |
| 返信 INSERT | `unique (ticket_id, client_message_id)`（0032） |
| Push Job 投入 | `notification_jobs.dedupe_key` unique + `on conflict do nothing` |
| Claim | `for update skip locked` |

同じ返信で 2 通届くことはない。

---

## 9. 監査

| Action | 記録先 | 理由 |
| --- | --- | --- |
| `ticket.notification_queued` | `admin_audit_logs` | 返信した管理者が actor |
| `notification_sent` / `failed` / `skipped` | `support_ticket_events` | Worker は service_role で `auth.uid()` が無い |

`admin_audit_logs.actor_user_id` は `not null`（0028）。
**0028 のスキーマを弱めないため**、Worker 側の結果は
`support_ticket_events`（`actor_type = 'system'`）に記録する。

利用者の既読化は監査ログへ入れない（日常操作のため）。

保存するのは `channel` / `attemptCount` / `errorCode` だけで、
本文・メール・Token は入れない。
