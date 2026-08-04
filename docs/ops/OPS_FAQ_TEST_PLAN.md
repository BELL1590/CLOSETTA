# CLOSETTA OPS-2 テスト計画（今回未実施）

作成: Phase OPS-2
状態: **全項目 未実施**

Phase OPS-2 はユーザー指示により **自動テストの実行を後回し**にした。
テストコードは追加・更新したが、**一度も実行していない**。

実施したのは `dart format` / `flutter analyze` / Ops `typecheck` / `lint` /
`build` の 5 つだけである。

> **Supabase 本番適用・Edge Function デプロイ・Cron 設定も未実施。**
> コード実装完了と本番利用可能を混同しないこと。

凡例:

- `unit` = Vitest（`ops/tests/`）または Flutter test（`test/`）
- `guard` = ソース検査（`test/*_guardrail_test.dart` / `ops/tests/*.test.ts`）
- `db` = 実 Supabase（ステージング）での SQL / RPC 実行
- `e2e` = 実端末・実 Remote 取得

---

## 1. Ops Permission / AAL2

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| P1 | `faq.read` なしで `/faq` が `/unauthorized` | unit | 未実施 |
| P2 | `faq.write` なしで「新規記事」ボタンが出ない | unit | 未実施 |
| P3 | `faq.write` なしで保存・公開ボタンが出ない | unit | 未実施 |
| P4 | 非 Admin が RPC を呼ぶと 42501 | db | 未実施 |
| P5 | `is_active = false` の Admin が 42501 | db | 未実施 |
| P6 | AAL1 で `faq.read` の SELECT が 0 件 | db | 未実施 |
| P7 | AAL1 で `save_ops_faq_draft` が 42501 | db | 未実施 |
| P8 | `readonly` ロールで閲覧のみ可能（保存不可） | db | 未実施 |
| P9 | UI Guard を迂回しても RPC が拒否する | db | 未実施 |

---

## 2. Ops 一覧・編集

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| L1 | 概要の取得失敗時に 0 ではなく取得失敗を表示 | unit | 未実施 |
| L2 | status / category / platform / plan / keyword / 更新日で絞り込める | unit | 未実施 |
| L3 | ページネーションが動く | unit | 未実施 |
| L4 | 一覧に本文を全文表示しない | unit | 未実施 |
| E1 | タイトル / 概要 / 本文の文字数が表示される | unit | 未実施 |
| E2 | Markdown プレビューが表示される | unit | 未実施 |
| E3 | HTML を入力すると警告が出る | unit | 未実施 |
| E4 | 画像記法を入力すると警告が出る | unit | 未実施 |
| E5 | 外部リンクを入力すると警告が出る | unit | 未実施 |
| E6 | 未保存変更の警告が出る | unit | 未実施 |
| E7 | 保存中は二重操作できない | unit | 未実施 |
| E8 | slug の形式エラーが入力欄付近に出る | unit | 未実施 |
| E9 | エラー表示に例外全文・SQL が出ない | unit | 未実施 |

---

## 3. Optimistic Lock / Version

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| V1 | `expected_version` 不一致で `OPS_FAQ_VERSION_CONFLICT` | db | 未実施 |
| V2 | Conflict 時に他管理者の内容を上書きしない | db | 未実施 |
| V3 | 保存のたびに `faq_article_versions` が 1 行増える | db | 未実施 |
| V4 | 過去 Version が変更されない（追記のみ） | db | 未実施 |
| V5 | 差分表示（行単位）が正しい | unit | 未実施 |
| V6 | Rollback で新しい Version が作られる | db | 未実施 |
| V7 | Rollback だけでは公開されない | db | 未実施 |
| V8 | Rollback にも Optimistic Lock が効く | db | 未実施 |

---

## 4. 公開 / 予約 / Archive

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| S1 | 「公開」と入力しないと実行できない | unit | 未実施 |
| S2 | 「予約」と入力しないと実行できない | unit | 未実施 |
| S3 | 「非公開」と入力しないと実行できない | unit | 未実施 |
| S4 | 未保存のまま公開・予約・非公開ができない | unit | 未実施 |
| S5 | 公開すると `published_version` が入る | db | 未実施 |
| S6 | 公開後に Snapshot が再生成される | db | 未実施 |
| S7 | 過去日時の予約が `FAQ_INVALID_SCHEDULE` | db | 未実施 |
| S8 | 365 日超の予約が拒否される | db | 未実施 |
| S9 | Archive で記事が削除されない | db | 未実施 |
| S10 | Archive 後に Snapshot から外れる | db | 未実施 |
| S11 | `publish-scheduled-faq` が予定時刻前の記事を公開しない | db | 未実施 |
| S12 | `publish-scheduled-faq` が冪等（対象 0 件で正常終了） | db | 未実施 |
| S13 | `FAQ_CRON_TOKEN` 不一致で 401 | db | 未実施 |

---

## 5. Snapshot

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| N1 | draft が Snapshot に入らない | db | 未実施 |
| N2 | 未到達の scheduled が Snapshot に入らない | db | 未実施 |
| N3 | archived が Snapshot に入らない | db | 未実施 |
| N4 | 非表示カテゴリが Snapshot に入らない | db | 未実施 |
| N5 | `created_by` / `updated_by` が payload に無い | guard | 未実施 |
| N6 | `change_note` が payload に無い | guard | 未実施 |
| N7 | checksum が `md5(payload)` と一致する | db | 未実施 |
| N8 | `get-public-faq-snapshot` が同一版で `updated:false` を返す | db | 未実施 |
| N9 | ETag が一致すると本文を返さない | db | 未実施 |
| N10 | 未知の locale が 400 | db | 未実施 |
| N11 | Rate Limit が効く | db | 未実施 |

---

## 6. Flutter FAQ

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| F1 | 同梱 Snapshot（18記事）が表示される | unit | 未実施 |
| F2 | Remote 成功時に Remote が優先される | unit | 未実施 |
| F3 | Remote 失敗時に Cache へフォールバックする | unit | 未実施 |
| F4 | Cache が無ければ同梱へフォールバックする | unit | 未実施 |
| F5 | 不正な Remote Snapshot を保存せず既存を維持する | unit | 未実施 |
| F6 | schemaVersion 不一致を拒否する | unit | 未実施 |
| F7 | 記事数 500 超を拒否する | unit | 未実施 |
| F8 | ID / slug 重複を拒否する | unit | 未実施 |
| F9 | 未知の categoryKey を拒否する | unit | 未実施 |
| F10 | 検索（title / summary / keywords / 本文）が動く | unit | 未実施 |
| F11 | カテゴリ絞り込みが動く | unit | 未実施 |
| F12 | `platforms` 条件で非表示になる | unit | 未実施 |
| F13 | `plans` 条件で非表示になる | unit | 未実施 |
| F14 | `minAppVersion` / `maxAppVersion` 条件が効く | unit | 未実施 |
| F15 | Version 比較が文字列比較でない（`1.10` > `1.9`） | unit | 未実施 |
| F16 | 不正な Version 条件の記事を表示しない | unit | 未実施 |
| F17 | HTML を含む記事を表示しない | unit | 未実施 |
| F18 | 外部リンクがタップできない（`GestureRecognizer` を作らない） | guard | 未実施 |
| F19 | 画像を描画しない | guard | 未実施 |
| F20 | データが無くても問い合わせ導線が出る | unit | 未実施 |
| F21 | 設定 →「よくある質問」で遷移できる | unit | 未実施 |
| F22 | FAQ 詳細 →「お問い合わせ」で ContactScreen へ遷移する | unit | 未実施 |
| F23 | 「役に立った」を送信できる | unit | 未実施 |
| F24 | 「解決しなかった」で理由を選べる | unit | 未実施 |
| F25 | 送信成功後は再送できない | unit | 未実施 |
| F26 | 送信失敗しても FAQ の閲覧を妨げない | unit | 未実施 |
| F27 | 起動ごとに Remote を取得しない（24時間間隔） | unit | 未実施 |
| F28 | 管理者向け記事が同梱 FAQ に存在しない | guard | 未実施 |

---

## 7. Backend Guardrail（ソース検査）

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| G1 | 管理テーブルに INSERT/UPDATE/DELETE ポリシーが無い | guard | 未実施 |
| G2 | SELECT ポリシーが `has_admin_permission('faq.read')` を要求 | guard | 未実施 |
| G3 | 書き込み RPC が `faq_require_write()` を呼ぶ | guard | 未実施 |
| G4 | すべての security definer が `set search_path = public` | guard | 未実施 |
| G5 | `anon` へ grant していない | guard | 未実施 |
| G6 | `get_public_faq_snapshot` が service_role のみ | guard | 未実施 |
| G7 | `record_faq_feedback` が service_role のみ | guard | 未実施 |
| G8 | 本文の HTML / 画像 / 外部リンクを CHECK が拒否 | guard | 未実施 |
| G9 | Snapshot 生成が `status = 'published'` だけを選ぶ | guard | 未実施 |
| G10 | Feedback に自由記述カラムが無い | guard | 未実施 |
| G11 | Feedback の日次 unique index がある | guard | 未実施 |
| G12 | 監査ログに title / body 全文を渡していない | guard | 未実施 |
| G13 | `ops/` に service_role が無い | guard | 未実施 |
| G14 | ビルド成果物に Secret が含まれない | guard | 未実施 |
| G15 | Flutter が管理テーブルを直接参照していない | guard | 未実施 |

---

## 8. 既存テストへの影響（OPS-2 で更新したもの）

| ファイル | 変更内容 | 状態 |
| --- | --- | --- |
| `ops/tests/appMeta.test.ts` | `faq` を available 側へ移動 | **未実行** |
| `ops/tests/faqContent.test.ts` | 新規追加（Markdown 検証・差分） | **未実行** |
| `test/faq_snapshot_test.dart` | 新規追加（Snapshot 検証・条件・検索） | **未実行** |
| `test/faq_guardrail_test.dart` | 新規追加（migration / Edge Function / 同梱 FAQ） | **未実行** |
| `test/ui7_settings_test.dart` | 影響の可能性あり（サポート欄に FAQ 行を追加） | **未実行** |
| `test/ui9_global_qa_test.dart` | 影響の可能性あり（Route 追加） | **未実行** |

**`ops/tests/` と `test/` の全件を実行して緑にするまで、OPS-2 は検証済みとしない。**

---

## 9. 実環境確認（コードでは完了にできない）

| # | 項目 | 状態 |
| --- | --- | --- |
| E1 | `0031` の本番 / ステージング適用 | **未実施** |
| E2 | `get-public-faq-snapshot` のデプロイ | **未実施** |
| E3 | `submit-faq-feedback` のデプロイ | **未実施** |
| E4 | `publish-scheduled-faq` のデプロイ | **未実施** |
| E5 | `FAQ_CRON_TOKEN` の設定と Cron 稼働 | **未実施** |
| E6 | 実端末での Remote FAQ 取得・更新 | **未確認** |
| E7 | 実端末での評価送信 | **未確認** |
| E8 | Cloudflare Access | **未実施** |
| E9 | Ops 本番 Hosting | **未実施** |
