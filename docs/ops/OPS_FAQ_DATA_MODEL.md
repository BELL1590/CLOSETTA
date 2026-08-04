# CLOSETTA FAQ データモデル（OPS-2）

作成: Phase OPS-2
関連 migration: `supabase/migrations/0031_ops_faq_cms.sql`

> **Supabase 本番適用・Edge Function デプロイ・Cron 設定は未実施。**
> コード実装完了と本番利用可能を混同しないこと。

---

## 0. 全体像

```text
[CLOSETTA Ops]  faq.read / faq.write（AAL2 必須）
   │  security definer RPC のみ（ブラウザから直接 INSERT/UPDATE しない）
   ▼
faq_categories ── faq_articles ── faq_article_versions（追記のみ）
                       │
                       └─ 公開中のものだけ ─▶ faq_publication_snapshots
                                                     │
                                                     ▼
                                     get-public-faq-snapshot（Edge Function）
                                                     │
                                                     ▼
[Flutter アプリ]  Remote → 端末キャッシュ → 同梱 assets/faq/faq_snapshot_ja.json
                                                     │
                                                     ▼
                                     submit-faq-feedback ─▶ faq_feedback
```

**アプリは管理テーブルを一切読まない。** 公開 Snapshot だけを受け取る。

---

## 1. faq_categories

| 列 | 型 | 備考 |
| --- | --- | --- |
| `id` | uuid | PK |
| `category_key` | text | unique・`^[a-z0-9][a-z0-9_-]{1,39}$`・**作成後変更不可** |
| `name` | text | 1〜60 文字 |
| `description` | text | 0〜200 文字 |
| `sort_order` | integer | 既定 0 |
| `is_active` | boolean | false なら Snapshot に含めない |
| `created_by` / `updated_by` | uuid | 監査用（Snapshot には出さない） |
| `created_at` / `updated_at` | timestamptz | `set_updated_at()` トリガ |

初期カテゴリ（migration で投入・冪等）:

`getting_started` はじめに / `account` アカウント / `item_registration` アイテム登録 /
`ai_features` AI機能 / `notifications` 通知 / `premium_billing` Premium・課金 /
`troubleshooting` 不具合・トラブル / `privacy_deletion` プライバシー・退会

---

## 2. faq_articles

| 列 | 制約 |
| --- | --- |
| `slug` | unique・`^[a-z0-9][a-z0-9-]{1,79}$` |
| `locale` | `ja` のみ |
| `title` | 1〜120 文字 |
| `summary` | 0〜240 文字 |
| `body_markdown` | 1〜12000 文字 |
| `search_keywords` | 最大 20 件・1 件 40 文字以内（トリガで検証） |
| `status` | `draft` / `scheduled` / `published` / `archived` |
| `platforms` | `all` / `android` / `ios`（トリガで検証・空不可） |
| `plans` | `all` / `free` / `premium`（トリガで検証・空不可） |
| `min_app_version` / `max_app_version` | `^[0-9A-Za-z._+-]{1,20}$` または null |
| `current_version` | 保存のたびに +1 |
| `published_version` | 公開時に `current_version` を写す |

### 状態遷移の必須条件

- `scheduled` は `scheduled_at` 必須
- `published` は `published_at` 必須

### 本文の禁止要素（CHECK 制約 + `faq_assert_safe_markdown()`）

| 禁止 | 判定 |
| --- | --- |
| HTML / script | `body_markdown !~ '<[A-Za-z!/]'` |
| 外部リンク | `body_markdown !~* '\]\(\s*(https?:\|//\|data:\|javascript:)'` |
| 画像 | `body_markdown !~ '!\['` |

同じ規則を Ops（`findMarkdownViolations`）と Flutter（`containsUnsafeMarkdown`）
にも持たせ、3 層で拒否する。

---

## 3. faq_article_versions

`unique (article_id, version)`。**上書きしない（追記のみ）。**

下書き保存・Rollback のたびに 1 行増える。`change_note` は 200 文字以内で、
**公開 Snapshot には含めない**（運用者向けの内部情報）。

---

## 4. faq_publication_snapshots

| 列 | 備考 |
| --- | --- |
| `snapshot_version` | `faq_snapshot_version_seq` から採番・unique |
| `payload` | 公開 FAQ 全体（jsonb） |
| `checksum` | `md5(payload::text)` |
| `article_count` | 公開中の記事数 |

### payload の形

```json
{
  "schemaVersion": 1,
  "snapshotVersion": 12,
  "generatedAt": "2026-08-04T00:00:00Z",
  "locale": "ja",
  "categories": [{ "key": "account", "name": "アカウント", "sortOrder": 20 }],
  "articles": [
    {
      "id": "uuid", "slug": "otp-not-received", "categoryKey": "account",
      "title": "…", "summary": "…", "bodyMarkdown": "…",
      "searchKeywords": ["OTP"], "platforms": ["all"], "plans": ["all"],
      "minAppVersion": null, "maxAppVersion": null,
      "sortOrder": 10, "publishedVersion": 2, "updatedAt": "…"
    }
  ]
}
```

### Snapshot に含めないもの

```text
draft / 未到達の scheduled / archived /
created_by / updated_by / 管理者ID / Audit 情報 /
内部メモ / change_note / 未公開 Version / メール / Token / Secret
```

`status = 'published'` の記事だけを SQL で選ぶため、構造的に混入しない。

---

## 5. faq_feedback

| 列 | 備考 |
| --- | --- |
| `article_id` | 公開中の記事のみ（RPC が検証） |
| `user_id` | 認証済みなら JWT から。クライアント指定不可 |
| `installation_id` | 未認証の重複防止・Rate Limit 用 |
| `helpful` | true / false |
| `reason_code` | `not_solved` / `outdated` / `unclear` / `wrong_platform` / `other` |
| `platform` | `android` / `ios` |
| `app_version` | `^[0-9A-Za-z._+-]{1,20}$` |

**自由記述は保存しない。メールも保存しない。**

重複防止: `unique (article_id, installation_id, (created_at at time zone 'utc')::date)`
＝ 同一端末・同一記事・同一 UTC 日で 1 件。

RLS は SELECT ポリシーを作らず、Ops へも**集計 RPC 経由**でしか出さない
（User ID / installation ID の一覧は取得も表示もしない）。

---

## 6. RLS まとめ

| テーブル | SELECT | INSERT / UPDATE / DELETE |
| --- | --- | --- |
| `faq_categories` | `has_admin_permission('faq.read')` | ポリシーなし（RPC のみ） |
| `faq_articles` | 同上 | ポリシーなし |
| `faq_article_versions` | 同上 | ポリシーなし |
| `faq_publication_snapshots` | 同上 | ポリシーなし |
| `faq_feedback` | **ポリシーなし**（集計 RPC 経由のみ） | ポリシーなし |

`has_admin_permission()` は「管理者である / `is_active` / Role に権限がある /
**AAL2**」を一括で確認する（0028）。

`authenticated` には `grant select` のみ。`service_role` だけが書き込める。

---

## 7. RPC 一覧

| RPC | 権限 | 用途 |
| --- | --- | --- |
| `get_ops_faq_summary()` | `faq.read` | 概要（件数・Snapshot・helpful 率） |
| `get_ops_faq_feedback_summary()` | `faq.read` | 評価分析（件数のみ） |
| `save_ops_faq_category(...)` | `faq.write` | カテゴリ作成・更新 |
| `delete_ops_faq_category(id)` | `faq.write` | 記事があれば 23503 で拒否 |
| `save_ops_faq_draft(...)` | `faq.write` | 下書き保存（Optimistic Lock） |
| `publish_ops_faq_article(id, expected)` | `faq.write` | 公開 |
| `schedule_ops_faq_article(id, at, expected)` | `faq.write` | 公開予約 |
| `archive_ops_faq_article(id, expected)` | `faq.write` | 非公開（削除しない） |
| `rollback_ops_faq_article(id, target, expected)` | `faq.write` | 過去版を新 Version として複製 |
| `rebuild_faq_publication_snapshot()` | `faq.write` | Snapshot 再生成 |
| `get_public_faq_snapshot(locale)` | service_role のみ | 公開 Snapshot 取得 |
| `publish_scheduled_faq_articles()` | service_role のみ | 予約公開（Cron） |
| `record_faq_feedback(...)` | service_role のみ | 評価記録 |

すべて `set search_path = public`・`auth.uid()` 判定・`public, anon` から revoke。

### Optimistic Lock

保存・公開・予約・Archive・Rollback は、画面が読んだ `current_version` を
`expected_version` として送る。DB と一致しない場合は `errcode = '40001'` を
raise し、Ops は `OPS_FAQ_VERSION_CONFLICT` として表示する
（他の管理者の更新を上書きしない）。

---

## 8. 監査 Action

```text
faq.category_created / faq.category_updated /
faq.draft_created / faq.draft_updated /
faq.published / faq.scheduled / faq.archived /
faq.rolled_back / faq.snapshot_rebuilt
```

記録するのは article ID / slug / version / status / categoryKey /
scheduledAt / snapshotVersion / articleCount のみ。
**title 全文・body 全文は記録しない**（`log_admin_audit` 側の
`assert_no_sensitive_text()` もメール・Token を拒否する）。
