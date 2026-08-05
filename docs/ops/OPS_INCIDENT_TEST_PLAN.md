# CLOSETTA OPS-4 テスト計画（今回未実施）

作成: Phase OPS-4
状態: **全項目 未実施**

Phase OPS-4 はユーザー指示により **自動テストの実行を後回し**にした。
テストコードは追加・更新したが、**一度も実行していない**。

実施したのは `dart format` / `flutter analyze` / Ops `typecheck` / `lint` /
`build` の 5 つだけである。

> **Supabase 本番適用・Edge Deploy・Cron・実端末 Remote 確認は未実施。**
> **Incident Push は自動送信しない。**

凡例:

- `unit` = Vitest（`ops/tests/`）または Flutter test（`test/`）
- `guard` = ソース検査（`test/*_guardrail_test.dart` / `ops/tests/*.test.ts`）
- `db` = 実 Supabase（ステージング）での SQL / RPC 実行
- `e2e` = 実端末での表示確認

---

## 1. Permission / AAL2 / RLS

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| P1 | `incident.read` なしで `/incidents` が `/unauthorized` | unit | 未実施 |
| P2 | `incident.write` なしで作成・編集ボタンが出ない | unit | 未実施 |
| P3 | `/incidents/new` が `incident.write` を要求する | unit | 未実施 |
| P4 | 非 Admin が RPC を呼ぶと 42501 | db | 未実施 |
| P5 | `is_active = false` の Admin が 42501 | db | 未実施 |
| P6 | AAL1 で `service_incidents` の SELECT が 0 件 | db | 未実施 |
| P7 | AAL1 で書き込み RPC が 42501 | db | 未実施 |
| P8 | `readonly` ロールで閲覧のみ可能 | db | 未実施 |
| P9 | UI Guard を迂回しても RPC が拒否する | db | 未実施 |
| P10 | 全テーブルに INSERT/UPDATE/DELETE ポリシーが無い | guard | 未実施 |
| P11 | `public_status_snapshots` にポリシーが無い | guard | 未実施 |
| P12 | `anon` へ grant していない | guard | 未実施 |
| P13 | 全 security definer が `set search_path = public` | guard | 未実施 |

---

## 2. 状態遷移

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| T1 | 許可された遷移だけが通る | db | 未実施 |
| T2 | `draft → resolved` のような未許可遷移が拒否される | db | 未実施 |
| T3 | `monitoring → identified` が拒否される | db | 未実施 |
| T4 | `resolved → investigating`（再発）が通る | db | 未実施 |
| T5 | 再発で `resolved_at` が null に戻る | db | 未実施 |
| T6 | `cancelled → draft` が通る | db | 未実施 |
| T7 | UI の遷移表が DB の遷移表と一致する | unit | 未実施 |
| T8 | 解決・取消で `banner_enabled` が false になる | db | 未実施 |
| T9 | 公開中の解決に公開 Update が必須 | db | 未実施 |
| T10 | 再発に「再発」の確認入力が必要 | unit | 未実施 |
| T11 | 解決に「解決」の確認入力が必要 | unit | 未実施 |
| T12 | 公開更新に「公開」の確認入力が必要 | unit | 未実施 |

---

## 3. Optimistic Lock

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| V1 | `expected_version` 不一致で `40001` | db | 未実施 |
| V2 | Ops が `OPS_INCIDENT_VERSION_CONFLICT` を表示する | unit | 未実施 |
| V3 | Conflict 時に他管理者の更新を上書きしない | db | 未実施 |
| V4 | 保存のたびに `current_version` が 1 増える | db | 未実施 |
| V5 | Update の `version` が上書きされない | db | 未実施 |
| V6 | 全書き込み RPC が `expected_version` を受け取る | guard | 未実施 |

---

## 4. 公開文と内部メモの分離

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| I1 | Snapshot に `internal_note` が入らない | guard | 未実施 |
| I2 | Snapshot に internal な Incident が入らない | guard | 未実施 |
| I3 | Snapshot に `created_by` / `updated_by` が入らない | guard | 未実施 |
| I4 | Snapshot に Admin ID / Audit / Secret が入らない | guard | 未実施 |
| I5 | Snapshot に Ticket ID / User 情報が入らない | guard | 未実施 |
| I6 | 公開 Update と内部メモが別の入力欄になっている | guard | 未実施 |
| I7 | 公開 Update と内部メモが別の State になっている | unit | 未実施 |
| I8 | `is_public` なら `public_message` 必須（CHECK） | guard | 未実施 |
| I9 | 内部メモだけの Update は Snapshot に入らない | db | 未実施 |
| I10 | Flutter に内部メモを描画するコードが無い | guard | 未実施 |

---

## 5. 内容検証（HTML・URL）

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| C1 | title の HTML が拒否される | db | 未実施 |
| C2 | summary の外部 URL が拒否される | db | 未実施 |
| C3 | `public_message` の画像記法が拒否される | db | 未実施 |
| C4 | `internal_note` も同様に検証される | db | 未実施 |
| C5 | Ops の入力欄で先に警告が出る | unit | 未実施 |
| C6 | `related_faq_slug` に URL を入れられない | db | 未実施 |
| C7 | `component_key` の形式が固定される | db | 未実施 |
| C8 | title 120 / summary 500 / public 2000 / note 4000 の境界 | db | 未実施 |

---

## 6. Snapshot

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| N1 | `snapshot_version` が単調増加する | db | 未実施 |
| N2 | checksum が `md5(payload)` と一致する | db | 未実施 |
| N3 | 1MB を超える Snapshot が拒否される | db | 未実施 |
| N4 | 公開・状態変更・バナー変更で再生成される | db | 未実施 |
| N5 | 内部メモの追加では再生成されない | db | 未実施 |
| N6 | 解決済みは直近 7 日分だけ入る | db | 未実施 |
| N7 | 無効な Component が Snapshot に入らない | db | 未実施 |
| N8 | `overallStatus` が重大度から決まる | db | 未実施 |
| N9 | 同一版なら `updated:false` を返す | db | 未実施 |
| N10 | checksum 一致でも本文を返さない | db | 未実施 |
| N11 | Rate Limit が効く | db | 未実施 |
| N12 | 過去 Snapshot が変更されない（追記のみ） | db | 未実施 |

---

## 7. Scheduled Worker

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| W1 | Secret 未設定で 500 | guard | 未実施 |
| W2 | Secret 不一致で 401 | guard | 未実施 |
| W3 | 開始時刻前の `scheduled` を進めない | db | 未実施 |
| W4 | 開始時刻を過ぎたら `investigating` になる | db | 未実施 |
| W5 | **自動で `resolved` にしない** | guard | 未実施 |
| W6 | 終了超過が `schedule_overdue` として 1 回だけ記録される | db | 未実施 |
| W7 | `for update skip locked` を使う | guard | 未実施 |
| W8 | 変化があれば Snapshot を再生成する | db | 未実施 |
| W9 | ログに Incident ID・本文が出ない | guard | 未実施 |
| W10 | **Worker から Push を送らない** | guard | 未実施 |

---

## 8. Ops 画面

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| O1 | 概要（進行中 / Critical / Major / 予定 / 解決24h / Banner）を表示 | unit | 未実施 |
| O2 | 概要の取得失敗時に 0 ではなく取得失敗を表示 | unit | 未実施 |
| O3 | status / severity / visibility / type / component / 日付で絞り込める | unit | 未実施 |
| O4 | ページネーションが動く | unit | 未実施 |
| O5 | 予定終了超過が一覧に出る | unit | 未実施 |
| O6 | 詳細で時系列が新しい順に並ぶ | unit | 未実施 |
| O7 | 内部メモに「内部メモ」ラベルが付く | unit | 未実施 |
| O8 | 本文を HTML として描画しない | guard | 未実施 |
| O9 | エラーが固定文言 + `OPS_INCIDENT_*` のみ | unit | 未実施 |
| O10 | 例外本文・SQL を表示しない | guard | 未実施 |
| O11 | Component の Key を変更できない | guard | 未実施 |
| O12 | 使用中 Component を無効化できない | db | 未実施 |
| O13 | **通知センターへ遷移しても自動送信しない** | guard | 未実施 |
| O14 | 障害画面に Push 送信 API が無い | guard | 未実施 |

---

## 9. Flutter サービス状況

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| F1 | 設定に「サービス状況」がある（FAQ の次） | unit | 未実施 |
| F2 | `/service-status` が未ログインでも開ける | unit | 未実施 |
| F3 | 全体状態・現在の障害・予定・解決済み・機能別を表示 | unit | 未実施 |
| F4 | 内部 Key を画面に出さない | guard | 未実施 |
| F5 | Admin ID を画面に出さない | guard | 未実施 |
| F6 | 取得失敗時に「状況を取得できません」と出す（正常と断定しない） | unit | 未実施 |
| F7 | キャッシュがあればキャッシュを表示する | unit | 未実施 |
| F8 | 不正 Snapshot を保存せず既存を維持する | unit | 未実施 |
| F9 | `schemaVersion` 不一致を拒否する | unit | 未実施 |
| F10 | Incident 100 件超を拒否する | unit | 未実施 |
| F11 | Update 1000 件超を拒否する | unit | 未実施 |
| F12 | public_id 重複を拒否する | unit | 未実施 |
| F13 | HTML を含む Incident を取り込まない | unit | 未実施 |
| F14 | 未知の status を表示しない | unit | 未実施 |
| F15 | 手動更新で取り直す | unit | 未実施 |
| F16 | 問い合わせ・FAQ 導線がある | unit | 未実施 |
| F17 | 本文を `Text` で描画する（自動リンク化しない） | guard | 未実施 |

---

## 10. Flutter バナー

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| B1 | 公開 / バナー有効 / 未解決のみ表示する | unit | 未実施 |
| B2 | 解決済みはバナーに出ない | unit | 未実施 |
| B3 | 優先度が高いものが先に出る | unit | 未実施 |
| B4 | 重大度を色だけでなく文字でも示す | unit | 未実施 |
| B5 | Dismiss で閉じられる | unit | 未実施 |
| B6 | `bannerDismissible = false` は閉じるボタンが出ない | unit | 未実施 |
| B7 | **`bannerDismissible = false` でもアプリ操作を妨げない** | unit | 未実施 |
| B8 | 閉じたあと `version` が増えたら再表示する | unit | 未実施 |
| B9 | 閉じたあと `version` が同じなら再表示しない | unit | 未実施 |
| B10 | 「詳細を見る」が `/service-status` へ遷移する | unit | 未実施 |
| B11 | 外部 URL・任意 Route を扱わない | guard | 未実施 |
| B12 | **Remote 失敗で Home が壊れない** | unit | 未実施 |
| B13 | Foreground 復帰 + 5 分経過で再取得する | unit | 未実施 |
| B14 | 5 分未満なら再取得しない | unit | 未実施 |
| B15 | Bottom Navigation を壊さない | unit | 未実施 |

---

## 11. 監査

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| A1 | 作成・更新・公開・状態変更が監査に残る | db | 未実施 |
| A2 | 監査ログに `public_message` 全文が入らない | guard | 未実施 |
| A3 | 監査ログに `internal_note` 全文が入らない | guard | 未実施 |
| A4 | 監査ログに Token / JWT / メール / Secret が入らない | guard | 未実施 |
| A5 | 本文は文字数だけを記録する | guard | 未実施 |
| A6 | イベント metadata に本文が入らない | guard | 未実施 |

---

## 12. OPS-3.1 表示補正

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| S1 | Outbox の `sent` を「通知済み」と表示しない | unit | 未実施 |
| S2 | Outbox の `sent` を「端末送信済み」と表示しない | unit | 未実施 |
| S3 | Outbox の `sent` を「配信完了」と表示しない | unit | 未実施 |
| S4 | Outbox の `sent` が「Pushキュー投入済み」になっている | unit | 未実施 |
| S5 | Push Job の状態が Outbox と分離表示される | unit | 未実施 |
| S6 | Push Job の `sent` が「FCM受付済み」になっている | unit | 未実施 |
| S7 | 端末到達を保証しない旨が UI に出る | unit | 未実施 |
| S8 | 通知処理・冪等・Retry を変更していない | guard | 未実施 |

---

## 13. 今回追加・更新したテストコード

| ファイル | 変更内容 | 状態 |
| --- | --- | --- |
| `test/incident_status_guardrail_test.dart` | 新規追加（migration / Edge Function / Flutter 側） | **未実行** |
| `test/service_status_model_test.dart` | 新規追加（Snapshot 検証・バナー・Dismiss） | **未実行** |
| `ops/tests/incidentContent.test.ts` | 新規追加（遷移・内容検証・画面検査） | **未実行** |
| `ops/tests/ticketNotification.test.ts` | OPS-3.1 表示補正の検査を追加 | **未実行** |
| `ops/tests/appMeta.test.ts` | `incidents` を available 側へ移動 | **未実行** |
| `test/ui7_settings_test.dart` | 影響の可能性あり（サポート欄に行を追加） | **未実行** |
| `test/ui9_global_qa_test.dart` | 影響の可能性あり（Route 追加） | **未実行** |
| `test/home_screen_test.dart` | 影響の可能性あり（Home にバナーを追加） | **未実行** |

**`ops/tests/` と `test/` の全件を実行して緑にするまで、OPS-4 は
検証済みとしない。**

---

## 14. 実環境確認（コードでは完了にできない）

| # | 項目 | 状態 |
| --- | --- | --- |
| E1 | `0034` の本番 / ステージング適用 | **未実施** |
| E2 | `get-public-service-status` のデプロイ | **未実施** |
| E3 | `process-scheduled-incidents` のデプロイ | **未実施** |
| E4 | `INCIDENT_CRON_TOKEN` の設定と Cron 稼働 | **未実施** |
| E5 | 実端末でのサービス状況表示 | **未確認** |
| E6 | 実端末でのバナー表示・Dismiss・再表示 | **未確認** |
| E7 | 障害 Push の実配信 | **未実施**（自動送信もしない） |
| E8 | Cloudflare Access | **未実施** |
| E9 | Ops 本番 Hosting | **未実施** |
| E10 | 外部監視サービス連携 | **未実装** |
