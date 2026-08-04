# CLOSETTA 問い合わせチケット データモデル（OPS-3）

作成: Phase OPS-3
関連 migration: `supabase/migrations/0032_ops_support_tickets.sql`

> **Supabase 本番適用・Edge Function Deploy・メール通知・Push 実配信は未実施。**
> コード実装完了と本番利用可能を混同しないこと。

---

## 0. 全体像

```text
[Flutter アプリ]  Edge Function のみ（管理テーブルへ直接アクセスしない）
   │  create / list / thread / message / close
   ▼
Edge Functions（service_role）
   │  security definer RPC
   ▼
support_tickets ─┬─ support_ticket_messages（利用者に見える会話）
                 ├─ support_ticket_internal_notes（利用者へ返さない）
                 ├─ support_ticket_events（履歴）
                 └─ support_ticket_label_links ── support_ticket_labels
                      support_ticket_macros / support_ticket_rate_limits
   ▲
   │  RLS（ticket.read + AAL2）+ security definer RPC
[CLOSETTA Ops]  /tickets
```

---

## 1. support_tickets

| 列 | 制約・意味 |
| --- | --- |
| `public_id` | unique・`^CLST-[0-9]{8}-[0-9A-Z]{6}$`。**UUID は外部表示しない** |
| `user_id` | 認証済みのみ。**クライアント入力から受け取らない**（JWT 由来） |
| `contact_email` | 妥当な形式のみ。Ops へは**マスクして返す** |
| `contact_email_hash` | sha-256。Rate Limit と重複検知に使う |
| `guest_access_token_hash` | sha-256 のみ。**平文は保存しない** |
| `installation_id` | Rate Limit / Guest の重複防止 |
| `category` | 9 値の allowlist |
| `subject` | 1〜120 文字 |
| `status` | `new` / `open` / `waiting_for_user` / `waiting_for_support` / `resolved` / `closed` / `spam` |
| `priority` | `low` / `normal` / `high` / `urgent`。**利用者は指定できない**（常に `normal` で作成） |
| `source` | `app_authenticated` / `app_guest` / `email_import` / `ops_created` |
| `platform` | `android` / `ios` |
| `app_version` | `^[0-9A-Za-z._+-]{1,20}$` |
| `assigned_admin_id` | 担当者（active な管理者のみ） |
| `first_response_due_at` / `resolution_due_at` | SLA 期限 |
| `unread_by_admin` / `unread_by_user` | 未読フラグ |
| `spam_score` / `is_spam` | 簡易スコア（URL 連投・同文連投） |
| `updated_at` | **Optimistic Lock の基準値** |

追加の整合性制約:

- `source = 'app_guest'` なら `guest_access_token_hash` 必須
  （＝ **public_id だけでは閲覧できない**）
- `source = 'app_authenticated'` なら `user_id` 必須

---

## 2. support_ticket_messages

利用者に見える会話。**編集も削除もしない。**

- `sender_type`: `user` / `admin` / `system`
- `body`: 1〜5000 文字
- `body_format`: `plain_text` のみ（Markdown / HTML を解釈しない）
- `client_message_id`: `unique (ticket_id, client_message_id)` で**二重送信防止**
- `is_visible_to_user`: 利用者 API はこれが true のものだけ返す

---

## 3. support_ticket_internal_notes

**利用者 API へ絶対に返さない。**

- `body`: 1〜5000 文字
- RLS の SELECT は `ticket.reply` を要求（`ticket.read` だけでは読めない）
- UPDATE / DELETE の経路を作らない

---

## 4. support_ticket_events

`ticket_created` / `user_replied` / `admin_replied` / `internal_note_added` /
`status_changed` / `priority_changed` / `assigned` / `unassigned` /
`label_added` / `label_removed` / `marked_spam` / `reopened` / `resolved` / `closed`

`metadata` に **本文全文・メール全文・Token を入れない**（件数・状態・ラベルキーのみ）。

---

## 5. Label / Macro / Rate Limit

- `support_ticket_labels`: 初期 8 ラベル（要調査 / 利用者待ち / 既知の不具合 /
  課金確認 / プライバシー / 不具合報告 / 要望 / 重要）
- `support_ticket_label_links`: `primary key (ticket_id, label_id)`
- `support_ticket_macros`: 差し込みは **`{{public_id}}` と `{{app_name}}` のみ**。
  氏名・メール・User ID は自動で入らない
- `support_ticket_rate_limits`: installation / email_hash 単位の補助カウンタ
  （判定そのものは `check_ticket_rate_limit()` が実績から行う）

---

## 6. RLS まとめ

| テーブル | SELECT | INSERT / UPDATE / DELETE |
| --- | --- | --- |
| `support_tickets` | `ticket.read` + カテゴリ範囲 | ポリシーなし |
| `support_ticket_messages` | 同上 | ポリシーなし |
| `support_ticket_events` | 同上 | ポリシーなし |
| `support_ticket_internal_notes` | **`ticket.reply`** + カテゴリ範囲 | ポリシーなし |
| `support_ticket_labels` | `ticket.read` | ポリシーなし |
| `support_ticket_label_links` | `ticket.read` + カテゴリ範囲 | ポリシーなし |
| `support_ticket_macros` | `ticket.reply` | ポリシーなし |
| `support_ticket_rate_limits` | **ポリシーなし** | ポリシーなし |

`has_admin_permission()` は「管理者 / `is_active` / Role に権限 / **AAL2**」を
一括で確認する（0028）。`authenticated` には `grant select` のみ。

### カテゴリ範囲（billing ロール）

`ticket_category_scope()` は `billing` ロールに対して
`{'premium_billing'}` を返し、それ以外は `null`（制限なし）。
RLS と各 RPC の両方で適用するため、一覧・詳細・集計のどれからも
範囲外のチケットは見えない（件数にも含まれない）。

---

## 7. Permission

| Permission | owner | operations_admin | support | billing | readonly |
| --- | :-: | :-: | :-: | :-: | :-: |
| ticket.read | ● | ● | ● | ●（premium_billing のみ） | ● |
| ticket.reply | ● | ● | ● | | |
| ticket.assign | ● | ● | ● | | |
| ticket.manage | ● | ● | | | |
| ticket.sensitive.read | ● | | | | |
| ticket.macro.manage | ● | ● | | | |

`ticket.sensitive.read` は**将来の本人確認・法務対応用に定義するだけ**で、
今回これを使う画面・API は無い（メール全文は誰にも返さない）。

---

## 8. RPC 一覧

### アプリ向け（service_role のみ・Edge Function から呼ぶ）

| RPC | 用途 |
| --- | --- |
| `create_support_ticket(...)` | 作成（Rate Limit 込み） |
| `get_user_support_tickets(user_id)` | 認証済みの一覧 |
| `get_support_ticket_thread(public_id, user_id, token_hash)` | スレッド取得 |
| `post_user_ticket_message(...)` | 返信（冪等・closed/spam 拒否） |
| `close_user_ticket(...)` | クローズ |
| `check_ticket_rate_limit(...)` | Rate Limit |
| `generate_ticket_public_id()` | public_id 生成 |

### Ops 向け（authenticated へ grant・Permission を内部で確認）

| RPC | 必要 Permission |
| --- | --- |
| `get_ops_ticket_summary()` | `ticket.read` |
| `get_ops_ticket_detail(id)` | `ticket.read` |
| `post_ops_ticket_reply(...)` | `ticket.reply` |
| `add_ops_ticket_internal_note(...)` | `ticket.reply` |
| `update_ops_ticket_status(...)` | `ticket.reply`（close/reopen/spam は `ticket.manage`） |
| `update_ops_ticket_priority(...)` | `ticket.manage` |
| `assign_ops_ticket(...)` | `ticket.assign` |
| `set_ops_ticket_labels(...)` | `ticket.reply` |
| `save_ops_ticket_macro(...)` | `ticket.macro.manage` |

すべて `set search_path = public`・`auth.uid()` 判定・`public, anon` から revoke。

### Optimistic Lock

返信・状態変更・優先度・担当・ラベルは、画面が読んだ `updated_at` を
`expected_updated_at` として送る。DB と一致しなければ `errcode = '40001'`
（`OPS_TICKET_VERSION_CONFLICT`）。

---

## 9. 状態遷移（DB で固定）

```text
new                 → open / waiting_for_user / waiting_for_support / resolved / spam
open                → waiting_for_user / waiting_for_support / resolved / closed / spam
waiting_for_support → waiting_for_user / resolved / closed / spam
waiting_for_user    → waiting_for_support / resolved / closed / spam
resolved            → waiting_for_support / closed
closed              → waiting_for_support
spam                → open（ticket.manage のみ）
```

- 利用者の返信: `new` / `open` / `waiting_for_user` / `resolved` → `waiting_for_support`
- 管理者の返信: → `waiting_for_user`（「返信後も open」は今回入れない）

---

## 10. SLA

`ticket_sla_due(priority, from)` が期限を決める。**営業時間計算は行わない**
（単純な経過時間）。

| priority | 初回返信 | 解決 |
| --- | --- | --- |
| urgent | 2 時間 | 24 時間 |
| high | 8 時間 | 72 時間 |
| normal | 24 時間 | 7 日 |
| low | 72 時間 | 14 日 |

Ops は「期限内 / まもなく期限 / 超過」を**文字と色の両方**で表示する。

---

## 11. 監査 Action

```text
ticket.replied / ticket.internal_note_added / ticket.status_changed /
ticket.priority_changed / ticket.assigned / ticket.unassigned /
ticket.labels_changed / ticket.marked_spam / ticket.reopened /
ticket.closed / ticket.macro_created / ticket.macro_updated
```

保存するのは public_id / status before-after / priority before-after /
担当の有無 / ラベルキー / 件数・本文の**文字数**だけ。

**保存しない**: Message 本文全文 / Internal Note 本文全文 / Email 全文 /
Guest Token / JWT / User ID 一覧。
