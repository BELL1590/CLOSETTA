# CLOSETTA OPS-3 テスト計画（今回未実施）

作成: Phase OPS-3
状態: **全項目 未実施**

Phase OPS-3 はユーザー指示により **自動テストの実行を後回し**にした。
テストコードは追加・更新したが、**一度も実行していない**。

実施したのは `dart format` / `flutter analyze` / Ops `typecheck` / `lint` /
`build` の 5 つだけである。

> **Supabase 本番適用・Edge Function Deploy・メール通知・Push 実配信は未実施。**
> コード実装完了と本番利用可能を混同しないこと。

凡例:

- `unit` = Vitest（`ops/tests/`）または Flutter test（`test/`）
- `guard` = ソース検査（`test/*_guardrail_test.dart` / `ops/tests/*.test.ts`）
- `db` = 実 Supabase（ステージング）での SQL / RPC 実行
- `e2e` = 実端末での作成・返信・クローズ

---

## 1. Permission / AAL2

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| P1 | `ticket.read` なしで `/tickets` が `/unauthorized` | unit | 未実施 |
| P2 | `ticket.reply` なしで返信欄・内部メモ欄が出ない | unit | 未実施 |
| P3 | `ticket.assign` なしで担当変更が出ない | unit | 未実施 |
| P4 | `ticket.manage` なしで優先度・Spam・Close が出ない | unit | 未実施 |
| P5 | `ticket.macro.manage` なしで `/tickets/macros` が拒否される | unit | 未実施 |
| P6 | 非 Admin が Ops RPC を呼ぶと 42501 | db | 未実施 |
| P7 | `is_active = false` の Admin が 42501 | db | 未実施 |
| P8 | AAL1 で `support_tickets` の SELECT が 0 件 | db | 未実施 |
| P9 | AAL1 で `post_ops_ticket_reply` が 42501 | db | 未実施 |
| P10 | `readonly` ロールで閲覧のみ可能（返信不可） | db | 未実施 |
| P11 | UI Guard を迂回しても RPC が拒否する | db | 未実施 |
| P12 | `billing` ロールが `premium_billing` 以外を読めない（件数にも出ない） | db | 未実施 |
| P13 | `ticket.sensitive.read` を使う API・画面が存在しない | guard | 未実施 |

---

## 2. Guest Ticket / アクセス制御

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| A1 | Guest 作成で平文 Token がレスポンスに 1 回だけ返る | db | 未実施 |
| A2 | DB に平文 Token が保存されない（hash のみ） | guard | 未実施 |
| A3 | `source = 'app_guest'` は `guest_access_token_hash` 必須（CHECK） | guard | 未実施 |
| A4 | public_id だけでスレッドを取得できない | db | 未実施 |
| A5 | 誤った Token でスレッドを取得できない | db | 未実施 |
| A6 | Token を Query に載せない（ヘッダのみ） | guard | 未実施 |
| A7 | Token をログ出力しない | guard | 未実施 |
| A8 | body の `user_id` を無視し JWT から解決する | guard | 未実施 |
| A9 | 他人の user_id を送っても他人の Ticket が返らない | db | 未実施 |
| A10 | `GuestTicketStore` の保存上限 20 件が効く | unit | 未実施 |
| A11 | Guest 一覧の照会回数上限（20）が効く | guard | 未実施 |
| A12 | Guest Token を画面に表示しない | guard | 未実施 |

---

## 3. 作成 / Rate Limit / 冪等

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| C1 | 認証済みで Ticket を作成できる | db | 未実施 |
| C2 | 未認証で連絡先メール必須になる | unit | 未実施 |
| C3 | 件名 1〜120 文字の境界 | db | 未実施 |
| C4 | 本文 1〜5000 文字の境界 | db | 未実施 |
| C5 | 未知の `category` を拒否する | db | 未実施 |
| C6 | 利用者が `priority` を指定できない（常に `normal`） | guard | 未実施 |
| C7 | `public_id` が `^CLST-[0-9]{8}-[0-9A-Z]{6}$` に一致する | db | 未実施 |
| C8 | installation 単位 1 時間 3 件で拒否される | db | 未実施 |
| C9 | installation 単位 1 日 10 件で拒否される | db | 未実施 |
| C10 | email_hash 単位 1 日 10 件で拒否される | db | 未実施 |
| C11 | 同じ `client_message_id` の二重送信が 1 件になる | db | 未実施 |
| C12 | `closed` / `spam` の Ticket へ利用者が返信できない | db | 未実施 |
| C13 | 作成時に `ticket_created` イベントが 1 件入る | db | 未実施 |
| C14 | `spam_score` が URL 連投・同文連投で上がる | unit | 未実施 |
| C15 | spam_score だけで自動ブロックしない | guard | 未実施 |

---

## 4. 状態遷移 / 優先度 / SLA

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| T1 | 許可された遷移だけが通る（`ticket_status_transition_allowed`） | db | 未実施 |
| T2 | `resolved` → `open` のような未許可遷移が拒否される | db | 未実施 |
| T3 | 利用者返信で `waiting_for_support` になる | db | 未実施 |
| T4 | 管理者返信で `waiting_for_user` になる | db | 未実施 |
| T5 | `closed` → `waiting_for_support`（再開）が動く | db | 未実施 |
| T6 | `spam` 指定・解除が `ticket.manage` を要求する | db | 未実施 |
| T7 | `priority` が 4 値の allowlist に限定される | db | 未実施 |
| T8 | 優先度変更で SLA 期限が再計算される | db | 未実施 |
| T9 | `ticket_sla_due()` が優先度別の期限を返す | db | 未実施 |
| T10 | `slaState()` が 期限内 / まもなく / 超過 を返す | unit | 未実施 |
| T11 | SLA を色だけでなく文字でも表示する | unit | 未実施 |
| T12 | 営業時間計算を行わない（単純経過時間） | guard | 未実施 |

---

## 5. Optimistic Lock

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| V1 | `expected_updated_at` 不一致で `40001` | db | 未実施 |
| V2 | Ops が `OPS_TICKET_VERSION_CONFLICT` を表示する | unit | 未実施 |
| V3 | Conflict 時に他管理者の更新を上書きしない | db | 未実施 |
| V4 | 返信・状態・優先度・担当・ラベルすべてに効く | db | 未実施 |
| V5 | Conflict 後の再読込で最新値が入る | unit | 未実施 |

---

## 6. Internal Note / Email マスク

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| I1 | 利用者 API が内部メモを返さない | guard | 未実施 |
| I2 | Flutter 側に内部メモを描画するコードが無い | guard | 未実施 |
| I3 | 内部メモの SELECT が `ticket.reply` を要求する | guard | 未実施 |
| I4 | 内部メモに「内部メモ」ラベルが色以外でも付く | unit | 未実施 |
| I5 | Ops 詳細がメールをマスクして表示する | unit | 未実施 |
| I6 | メール全文を返す API が存在しない | guard | 未実施 |
| I7 | `mask_contact_email()` が想定どおりマスクする | db | 未実施 |
| I8 | 管理者 ID を先頭 8 文字だけ表示する | unit | 未実施 |

---

## 7. Ops 画面

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| O1 | 概要（未対応 / SLA 超過 / 今日の新規）を表示する | unit | 未実施 |
| O2 | 概要の取得失敗時に 0 ではなく取得失敗を表示する | unit | 未実施 |
| O3 | status / priority / category / 担当 / keyword で絞り込める | unit | 未実施 |
| O4 | ページネーションが動く | unit | 未実施 |
| O5 | 一覧に本文全文・メール全文を出さない | unit | 未実施 |
| O6 | 詳細で会話が時系列に並ぶ | unit | 未実施 |
| O7 | 返信が plain text として描画される（`dangerouslySetInnerHTML` 不使用） | guard | 未実施 |
| O8 | 自動リンク化しない | guard | 未実施 |
| O9 | 返信・内部メモが送信中に二重操作できない | unit | 未実施 |
| O10 | 担当割当・解除ができる | unit | 未実施 |
| O11 | ラベルの付け外しができる | unit | 未実施 |
| O12 | Macro の作成・更新ができる | unit | 未実施 |
| O13 | Macro の差し込みが `{{public_id}}` / `{{app_name}}` のみ | unit | 未実施 |
| O14 | エラー表示が固定文言 + `OPS_TICKET_*` コードのみ | unit | 未実施 |
| O15 | 例外本文・SQL・スタックトレースを表示しない | guard | 未実施 |
| O16 | Close / Spam に確認操作がある | unit | 未実施 |

---

## 8. Flutter サポート

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| F1 | ContactScreen が残っている（削除していない） | guard | 未実施 |
| F2 | メール問い合わせ fallback が動く | unit | 未実施 |
| F3 | `ContactScreen.mailBody()` / `mailSubject` の互換が保たれている | unit | 未実施 |
| F4 | ContactScreen に FAQ 候補（最大 3 件）が出る | unit | 未実施 |
| F5 | ContactScreen から「アプリ内で問い合わせる」へ遷移できる | unit | 未実施 |
| F6 | ContactScreen から「お問い合わせ履歴」へ遷移できる | unit | 未実施 |
| F7 | 認証済みで Ticket を作成できる | unit | 未実施 |
| F8 | Guest で Ticket を作成し Token を保存する | unit | 未実施 |
| F9 | Guest Token を SharedPreferences 以外へ書かない | guard | 未実施 |
| F10 | Ticket 一覧が表示される | unit | 未実施 |
| F11 | 一覧が空でも問い合わせ導線が出る | unit | 未実施 |
| F12 | 取得失敗でも問い合わせ導線が出る | unit | 未実施 |
| F13 | 詳細で会話が表示される | unit | 未実施 |
| F14 | 詳細から返信できる | unit | 未実施 |
| F15 | 返信失敗時に入力内容を保持する | unit | 未実施 |
| F16 | クローズに確認ダイアログが出る | unit | 未実施 |
| F17 | クローズ済みで返信欄が出ない | unit | 未実施 |
| F18 | 本文を `Text` で描画する（HTML を解釈しない） | guard | 未実施 |
| F19 | 内部メモ・担当者・優先度・メールを表示しない | guard | 未実施 |
| F20 | Flutter が Ticket 管理テーブルへ直接アクセスしない | guard | 未実施 |
| F21 | Push Token / JWT / 画像 / 位置情報を送らない | guard | 未実施 |
| F22 | 作成画面に「一緒に送られる情報」の説明がある | unit | 未実施 |
| F23 | Backend 失敗時も ContactScreen が使える | unit | 未実施 |
| F24 | Push type / Deep Link の allowlist を変更していない | guard | 未実施 |

---

## 9. Backend Guardrail（ソース検査）

| # | 内容 | 種別 | 状態 |
| --- | --- | --- | --- |
| G1 | Ticket 系テーブルに INSERT/UPDATE/DELETE ポリシーが無い | guard | 未実施 |
| G2 | SELECT ポリシーが `has_admin_permission('ticket.read')` を要求する | guard | 未実施 |
| G3 | 内部メモの SELECT が `ticket.reply` を要求する | guard | 未実施 |
| G4 | 書き込み RPC が `ticket_require(...)` を呼ぶ | guard | 未実施 |
| G5 | すべての security definer が `set search_path = public` | guard | 未実施 |
| G6 | `public, anon` から revoke している | guard | 未実施 |
| G7 | アプリ向け RPC が service_role のみに grant されている | guard | 未実施 |
| G8 | `support_ticket_rate_limits` にポリシーが無い | guard | 未実施 |
| G9 | `body_format` が `plain_text` に限定される | guard | 未実施 |
| G10 | `unique (ticket_id, client_message_id)` がある | guard | 未実施 |
| G11 | 監査ログへ本文全文・メール・Token を渡していない | guard | 未実施 |
| G12 | イベント `metadata` に本文全文が入らない | guard | 未実施 |
| G13 | `ops/` に service_role が無い | guard | 未実施 |
| G14 | ビルド成果物に Secret が含まれない | guard | 未実施 |
| G15 | 添付ファイル機能が実装されていない | guard | 未実施 |
| G16 | Edge Function が `../_shared` を import しない（単一ファイル） | guard | 未実施 |

---

## 10. 今回追加・更新したテストコード

| ファイル | 変更内容 | 状態 |
| --- | --- | --- |
| `test/ticket_guardrail_test.dart` | 新規追加（migration / Edge Function / Flutter 側の検査） | **未実行** |
| `test/support_ticket_model_test.dart` | 新規追加（モデル・状態・GuestTicketStore） | **未実行** |
| `ops/tests/ticketContent.test.ts` | 新規追加（遷移・SLA・Macro 差し込み） | **未実行** |
| `ops/tests/appMeta.test.ts` | `tickets` を available 側へ移動 | **未実行** |
| `test/ui7_legal_ai_contact_test.dart` | 影響の可能性あり（ContactScreen 改修） | **未実行** |
| `test/ui9_global_qa_test.dart` | 影響の可能性あり（Route 追加） | **未実行** |

**`ops/tests/` と `test/` の全件を実行して緑にするまで、OPS-3 は検証済みとしない。**

---

## 11. 実環境確認（コードでは完了にできない）

| # | 項目 | 状態 |
| --- | --- | --- |
| E1 | `0032` の本番 / ステージング適用 | **未実施** |
| E2 | `create-support-ticket` のデプロイ | **未実施** |
| E3 | `list-my-support-tickets` のデプロイ | **未実施** |
| E4 | `get-support-ticket-thread` のデプロイ | **未実施** |
| E5 | `post-support-ticket-message` のデプロイ | **未実施** |
| E6 | `submit-ticket-close` のデプロイ | **未実施** |
| E7 | 実端末での Ticket 作成・返信・クローズ | **未確認** |
| E8 | Guest Token の実挙動（hash 比較） | **未確認** |
| E9 | Rate Limit の実挙動 | **未確認** |
| E10 | メール Provider 設定・返信通知 | **未実施** |
| E11 | `support_reply` Push の実配信 | **未実施** |
| E12 | Cloudflare Access | **未実施** |
| E13 | Ops 本番 Hosting | **未実施** |
