# CLOSETTA 問い合わせチケット セキュリティ設計（OPS-3）

作成: Phase OPS-3

> **Supabase 本番適用・Edge Function Deploy・メール通知・Push 実配信は未実施。**
> コード実装完了と本番利用可能を混同しないこと。

このファイルに **Secret・Guest Token・実メールアドレスを書かないこと。**

---

## 1. 守る資産

| # | 資産 | 影響 |
| --- | --- | --- |
| A1 | 問い合わせ本文（不具合・課金・退会の相談） | プライバシー侵害 |
| A2 | 連絡先メールアドレス | 迷惑メール・なりすまし |
| A3 | Guest Access Token | 他人の問い合わせの閲覧・返信 |
| A4 | 内部メモ | 運用の内部情報の漏洩 |
| A5 | 担当者・管理者 ID | 個人の特定 |
| A6 | 監査ログ | 事後追跡の不能化 |

---

## 2. 脅威と対策

| # | 脅威 | 対策 |
| --- | --- | --- |
| T1 | public_id を推測して他人の問い合わせを見る | `public_id` はランダム 6 文字（32 文字集合）を含む形式。かつ**public_id だけでは開けない**（JWT 一致か Token hash 一致が必須） |
| T2 | Guest Token が DB から漏れて悪用される | DB には **sha-256 hash のみ**保存。平文は作成レスポンスで 1 回だけ返す |
| T3 | Token が URL・ログ・アクセスログに残る | Token は **`x-ticket-access-token` ヘッダ**でのみ送る。Query に載せない。ログにも出さない |
| T4 | クライアントが他人の user_id を詐称する | body から `user_id` を受け取らない。Edge Function が JWT から取り出す |
| T5 | 内部メモが利用者に見える | 利用者 API（`get_support_ticket_thread`）が `support_ticket_messages` の `is_visible_to_user` だけを返す。内部メモテーブルには触らない。RLS も `ticket.reply` を要求 |
| T6 | Ops からメール全文が漏れる | 詳細 RPC が `mask_contact_email()` の結果だけを返す。**全文を返す API は無い** |
| T7 | 権限のない管理者が返信・割当・クローズする | すべての書き込み RPC が `ticket_require(...)` で Permission を確認（AAL2 込み） |
| T8 | `billing` ロールが無関係な問い合わせを読む | `ticket_category_scope()` が `premium_billing` だけに絞る。RLS と全 RPC の両方に適用（件数にも出ない） |
| T9 | 他の担当者の更新を上書きする | `expected_updated_at` による Optimistic Lock（不一致は 40001） |
| T10 | 大量作成・連投による妨害 | `check_ticket_rate_limit()`（installation 単位で 1 時間 3 件 / 1 日 10 件、email_hash 単位で 1 日 10 件） |
| T11 | 二重送信で会話が重複する | `unique (ticket_id, client_message_id)` |
| T12 | HTML / script を仕込んだ本文で XSS | `body_format` は `plain_text` のみ。Ops は React のテキストノードとして描画（`dangerouslySetInnerHTML` を使わない）。Flutter も `Text` で描画。**自動リンク化もしない** |
| T13 | URL 連投・同文連投のスパム | Edge Function が簡易 `spam_score` を計算して保存。`ticket.manage` が spam 指定できる |
| T14 | 監査ログから本文・メールが漏れる | `log_admin_audit` には public_id・状態・件数・**文字数**のみ渡す。0028 の `assert_no_sensitive_text()` がメール形・JWT 形も拒否 |
| T15 | 添付ファイル経由のマルウェア | **添付ファイルは今回実装しない**（OPS-3.1 で Malware Scan・EXIF 除去・容量制限・保存期間を設計してから） |
| T16 | ブラウザ / アプリからテーブルを直接書く | 全テーブルで INSERT / UPDATE / DELETE のポリシーを作らない。`authenticated` には `grant select` のみ |

---

## 3. Guest Ticket の設計

```text
作成時:
  Edge Function が 256bit のランダム Token を生成
  → 平文は作成レスポンスで 1 回だけ返す
  → DB には sha-256 hash のみ保存

以後の閲覧・返信:
  public_id + x-ticket-access-token（ヘッダ）
  → サーバーで hash 比較
```

**禁止事項（実装で守っていること）**

- Token を DB へ平文保存しない
- Token をログへ出さない（保存失敗時も型名だけ）
- Token を URL Query に入れない
- User ID をクライアント入力から受け取らない
- public_id だけで閲覧可能にしない

**端末を失った Guest Ticket の復旧は今回実装しない。**
メール通知・本人確認を実装する後続 Phase で対応する。

Flutter 側は `GuestTicketStore`（SharedPreferences）に
`publicId` / `accessToken` / `savedAt` を保存する。UI から
SharedPreferences を直接呼ばず、Token を画面へ出さない。

---

## 4. アプリが送る情報

送る:

```text
アプリ Version / OS / locale / installation_id / 認証済みか
件名・本文（利用者が入力したもの）
連絡先メール（未ログイン時のみ必須）
```

**送らない:**

```text
Push Token / JWT / 服の画像 / 位置情報 /
登録アイテム一覧 / AI 入力の全文
```

問い合わせ作成画面にこの説明を明示している。

---

## 5. Ops 側の表示ルール

- メールは常にマスク（`s***@example.com`）。全文表示の機能は作らない
- 管理者 ID は先頭 8 文字のみ表示
- 内部メモには必ず「内部メモ」ラベルを付ける（色だけに依存しない）
- 会話・内部メモは `white-space: pre-wrap` の**テキスト**として描画。
  リンクを自動生成しない
- User ID の一覧を画面へ出さない
- エラーは固定文言 + 短いコード（`OPS_TICKET_*`）のみ。
  例外本文・SQL・スタックトレースを出さない

---

## 6. 残存リスク

| # | 内容 | 扱い |
| --- | --- | --- |
| K1 | Guest が端末を失うと自分の問い合わせを追えない | 仕様。メール通知を実装する後続 Phase で対応 |
| K2 | Rate Limit はインスタンス跨ぎでなく DB 実績ベース | 実績カウントで判定するため跨いでも効く。閾値の調整は運用後 |
| K3 | spam_score は簡易ヒューリスティック | 自動でブロックはしない。`ticket.manage` の人が判断する |
| K4 | Edge Functions の CORS は `*` のまま | 既存方針どおり。認可は JWT / Token hash / Permission で行う |
| K5 | メール通知・Push 通知は未実装 | `support_reply` の枠だけ設計。実配信は後続 Phase |
| K6 | 添付ファイル未対応 | OPS-3.1 |

---

## 7. 未確認（コードでは完了にできない）

- 本番 Supabase への `0032` 適用
- Edge Function 5 種のデプロイ
- 実端末での作成・返信・クローズ
- Guest Token の実挙動（hash 比較）
- Rate Limit の実挙動
- Cloudflare Access
