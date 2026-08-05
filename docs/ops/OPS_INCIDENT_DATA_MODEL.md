# CLOSETTA 障害管理 データモデル（OPS-4）

作成: Phase OPS-4
関連 migration: `supabase/migrations/0034_ops_incident_status.sql`

> **Supabase 本番適用・Edge Deploy・Cron・実端末 Remote 確認は未実施。**
> **Incident Push は自動送信しない。**
> コード実装完了と本番利用可能を混同しないこと。

---

## 0. 全体像

```text
[Ops /incidents]  incident.read / incident.write（AAL2 必須）
   │  security definer RPC のみ
   ▼
service_components ─┬─ incident_components ── service_incidents
                    ├─ incident_updates（公開文 + 内部メモ）
                    └─ incident_events（機械的な履歴）
   │  公開分だけを抽出
   ▼
public_status_snapshots ──▶ get-public-service-status（Verify JWT OFF）
                                        │
                                        ▼
[Flutter]  Remote → 端末キャッシュ → 「状況を取得できません」
                                        │
                                        ▼
                          Home のバナー / /service-status
```

**アプリは管理テーブルを読まない**（Snapshot のみ）。

---

## 1. service_components

| 列 | 意味 |
| --- | --- |
| `component_key` | 内部 Key（`^[a-z][a-z0-9_]{1,39}$`）。**利用者へ表示しない** |
| `name` | 利用者向けの表示名（1〜40 文字） |
| `description` | 補足（〜200 文字） |
| `sort_order` | 表示順 |
| `is_active` | 無効にすると Snapshot から外れる |

初期 17 件（アプリ全体 / ログイン / メール認証 / Google / Apple / データ保存 /
画像 / アイテム登録 / AI写真解析 / AIコーデ提案 / 天気 / Premium・課金 / 広告 /
通知 / よくある質問 / お問い合わせ / 運営管理）。

Key はあとから変更できない（更新 RPC が Key を触らない）。

---

## 2. service_incidents

| 列 | 制約・意味 |
| --- | --- |
| `public_id` | unique・`^INC-[0-9]{8}-[0-9A-Z]{6}$` |
| `title` | 1〜120 文字。HTML・画像・外部 URL 禁止 |
| `summary` | 1〜500 文字。同上 |
| `severity` | `maintenance` / `minor` / `major` / `critical` |
| `status` | `draft` / `scheduled` / `investigating` / `identified` / `monitoring` / `resolved` / `cancelled` |
| `visibility` | `internal` / `public`。**既定は `internal`** |
| `incident_type` | `incident` / `maintenance` / `degraded_performance` |
| `scheduled_start_at` / `scheduled_end_at` | start < end（CHECK）・最大 180 日先（関数） |
| `banner_enabled` / `banner_dismissible` / `banner_priority` | アプリ内バナー（0〜100） |
| `related_faq_slug` | slug 形式のみ。**URL は入れられない**（CHECK） |
| `related_ticket_label_key` | ラベル Key のみ |
| `current_version` | **Optimistic Lock の基準値** |
| `created_by` / `updated_by` | 管理者 ID。**Snapshot には含めない** |

---

## 3. incident_components

`primary key (incident_id, component_id)`。

`impact`: `operational` / `degraded` / `partial_outage` / `major_outage` /
`maintenance`。

---

## 4. incident_updates

**公開文と内部メモを同じ行に持つが、利用者向け API は
`public_message` だけを返す。**

| 列 | 制約 |
| --- | --- |
| `version` | `unique (incident_id, version)`。**上書きしない**（常に採番） |
| `public_message` | 1〜2000 文字。HTML・外部 URL 禁止 |
| `internal_note` | 〜4000 文字。**利用者へ返さない** |
| `is_public` | true なら `public_message` 必須（CHECK） |

Snapshot に入るのは `is_public = true` かつ `public_message is not null` のものだけ。

---

## 5. incident_events

`created` / `updated` / `published` / `update_added` / `internal_note_added` /
`status_changed` / `components_changed` / `banner_changed` / `scheduled` /
`schedule_overdue` / `resolved` / `reopened` / `cancelled` / `snapshot_rebuilt`

`before_value` / `after_value` には **状態・件数・Key だけ**を入れる
（本文全文・メール・Token・Secret は入れない）。

---

## 6. public_status_snapshots

| 列 | 意味 |
| --- | --- |
| `snapshot_version` | unique・`status_snapshot_version_seq` から採番 |
| `payload` | 公開情報。**1MB 上限**（CHECK） |
| `checksum` | `md5(payload)`。ETag 相当 |
| `incident_count` / `active_incident_count` | 集計 |

### payload に含めるもの

```text
schemaVersion / snapshotVersion / generatedAt / overallStatus
components（key・表示名・説明・影響度）
incidents（publicId・title・summary・severity・status・type・
           banner設定・version・componentKeys・公開Update・日時）
```

### payload に含めないもの

```text
internal な Incident / internal_note / created_by / updated_by /
Admin ID / Audit 情報 / Secret / Ops URL / Ticket ID / User 情報
```

解決済みは直近 7 日分だけ、Incident は最大 100 件。

---

## 7. RLS

| テーブル | SELECT | INSERT / UPDATE / DELETE |
| --- | --- | --- |
| `service_components` | `incident.read` | ポリシーなし |
| `service_incidents` | `incident.read` | ポリシーなし |
| `incident_components` | `incident.read` | ポリシーなし |
| `incident_updates` | `incident.read` | ポリシーなし |
| `incident_events` | `incident.read` | ポリシーなし |
| `public_status_snapshots` | **ポリシーなし** | ポリシーなし |

`has_admin_permission()` が「管理者 / `is_active` / Role に権限 / **AAL2**」を
一括で確認する（0028）。`authenticated` には `grant select` のみ。

**Public Snapshot テーブルは Flutter から直接 SELECT できない**（RPC 経由のみ）。

---

## 8. 状態遷移（DB で固定）

```text
draft         → investigating / scheduled / cancelled
scheduled     → investigating / cancelled / resolved
investigating → identified / monitoring / resolved / cancelled
identified    → investigating / monitoring / resolved
monitoring    → investigating / resolved
resolved      → investigating（再発。Ops で「再発」と入力）
cancelled     → draft
```

`incident_transition_allowed(from, to)` が判定する。表に無い遷移は
`INCIDENT_INVALID_TRANSITION`。

- 解決・取消では `banner_enabled` を自動で false にする
- 公開中の Incident を解決するときは **公開 Update が必須**
- 再発（`resolved → investigating`）では `resolved_at` を null に戻す

---

## 9. RPC 一覧

### 参照（authenticated へ grant・内部で Permission を確認）

| RPC | 必要 Permission |
| --- | --- |
| `get_ops_incident_summary()` | `incident.read` |
| `get_ops_incident(id)` | `incident.read` |
| `get_ops_incident_timeline(id)` | `incident.read` |
| `get_ops_component_status()` | `incident.read` |

一覧は RLS 付きの `service_incidents` SELECT を使う。

### 書き込み（すべて `incident.write` + AAL2 + Optimistic Lock）

| RPC | 用途 |
| --- | --- |
| `save_ops_incident_draft(...)` | 作成・編集 |
| `publish_ops_incident(id, visibility, version)` | 公開 / 非公開 |
| `schedule_ops_maintenance(...)` | メンテナンス予約 |
| `add_ops_incident_update(...)` | 公開 Update / 内部メモ |
| `change_ops_incident_status(...)` | 状態変更 |
| `set_ops_incident_components(...)` | 影響範囲 |
| `set_ops_incident_banner(...)` | バナー設定 |
| `save_ops_service_component(...)` | 構成要素 |
| `rebuild_ops_status_snapshot()` | Snapshot 再生成 |

### service_role のみ

```text
incident_require / incident_assert_safe_text / incident_assert_schedule /
incident_assert_version / incident_fetch / generate_incident_public_id /
build_public_status_payload / rebuild_public_status_snapshot /
get_public_status_snapshot / process_scheduled_incidents
```

すべて `set search_path = public`・`public, anon` から revoke。

### Optimistic Lock

書き込みは画面が読んだ `version` を `expected_version` として送る。
不一致は `errcode = '40001'`（`OPS_INCIDENT_VERSION_CONFLICT`）。
成功のたびに `current_version` が 1 増える。

---

## 10. Scheduled Worker

`process_scheduled_incidents()`（`process-scheduled-incidents` から呼ぶ）

- 開始予定を過ぎた `scheduled` → `investigating`（`for update skip locked`）
- 終了予定を過ぎたメンテナンスは `schedule_overdue` イベントを 1 回だけ記録
- **自動で `resolved` にはしない**（運営者が確定する）
- 変化があれば Snapshot を再生成

---

## 11. 監査 Action

```text
incident.created / incident.updated / incident.published /
incident.update_published / incident.internal_note_added /
incident.status_changed / incident.components_changed /
incident.banner_changed / incident.resolved / incident.reopened /
incident.cancelled / incident.snapshot_rebuilt
```

保存するのは public_id / severity / status before-after / visibility /
component keys / banner 設定 / 本文の**文字数**だけ。

**保存しない**: `public_message` 全文 / `internal_note` 全文 / Token /
JWT / メール / Secret。

---

## 12. Phase OPS-4 §1 の表示補正（OPS-3.1）

`get_ops_ticket_push_job_state(ticket_id)` を追加した。

Outbox の `sent` は「`notification_jobs` を作れた」まで。
Push Job 側の状態（`queued` / `sending` / `sent` / `skipped` / `failed` /
`retry`）は **別物として** 返す。

通知処理そのもの・冪等・Retry は変更していない（参照のみ）。
