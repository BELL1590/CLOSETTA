# CLOSETTA 障害管理 セキュリティ設計（OPS-4）

作成: Phase OPS-4

> **Supabase 本番適用・Edge Deploy・Cron・実端末 Remote 確認は未実施。**
> **Incident Push は自動送信しない。**
> コード実装完了と本番利用可能を混同しないこと。

このファイルに **Secret・Token・実メールアドレスを書かないこと。**

---

## 1. 守る資産

| # | 資産 | 影響 |
| --- | --- | --- |
| A1 | 内部メモ（原因・対応の内部情報） | 運用情報の漏洩・混乱 |
| A2 | 非公開の障害情報 | 未確定情報の拡散 |
| A3 | 管理者 ID | 個人の特定 |
| A4 | Cron Secret | 予定処理の不正実行 |
| A5 | 監査ログ | 事後追跡の不能化 |
| A6 | 利用者のアプリ体験 | 誤った全画面ブロックで操作不能 |

---

## 2. 脅威と対策

| # | 脅威 | 対策 |
| --- | --- | --- |
| T1 | 内部メモが利用者に見える | Snapshot 生成が `is_public = true` の `public_message` だけを拾う。`internal_note` を参照しない |
| T2 | 未公開の障害が見える | Snapshot が `visibility = 'public'` だけを拾う。`draft` / `cancelled` も除外 |
| T3 | Snapshot から管理者が特定される | `created_by` / `updated_by` / Admin ID を payload に入れない |
| T4 | アプリが管理テーブルを直接読む | `public_status_snapshots` に SELECT ポリシーを作らない。取得は Edge Function（service_role）経由のみ |
| T5 | ブラウザから直接 INSERT / UPDATE | 全テーブルで INSERT / UPDATE / DELETE のポリシーを作らない。`authenticated` は `grant select` のみ |
| T6 | 権限のない管理者が編集する | 全書き込み RPC が `incident_require('incident.write')`（AAL2 込み） |
| T7 | 他の担当者の更新を上書きする | `expected_version` による Optimistic Lock（不一致は 40001） |
| T8 | 任意の状態へ飛ばす | `incident_transition_allowed()` で遷移表を DB に固定 |
| T9 | 本文に HTML / script を仕込む | `incident_assert_safe_text()` が HTML・画像・URL を拒否。Ops も Flutter もテキストとして描画（自動リンク化しない） |
| T10 | 本文に外部 URL を書いて誘導する | 同上。`related_faq_slug` も slug 形式のみ（URL 不可） |
| T11 | バナーから任意 Route / 外部 URL へ飛ばす | バナーの遷移先は固定（サービス状況 / FAQ / お問い合わせ）。Route を payload から受け取らない |
| T12 | Critical バナーでアプリが使えなくなる | バナーは上部の 1 枚のみ。全画面ブロック・モーダルを実装しない。`bannerDismissible = false` でも操作を妨げない |
| T13 | Remote 障害でアプリが壊れる | 取得失敗は例外にせず、キャッシュ →「状況を取得できません」の順にフォールバック。Home は通常表示 |
| T14 | 巨大 Snapshot でアプリが固まる | DB の CHECK で 1MB 上限。アプリ側でも Incident 100 件 / Update 1000 件を超えたら取り込まない |
| T15 | 不正な Snapshot をキャッシュへ書く | `schemaVersion` 不一致・public_id 重複・HTML 混入・形式不正は保存しない（既存キャッシュを維持） |
| T16 | 障害情報から誤って一斉 Push する | **Incident から Push を送る API を作らない。** 通知センターへの遷移リンクだけ置き、dryRun・テスト送信・二段階確認を維持 |
| T17 | Cron が誰でも叩ける | `INCIDENT_CRON_TOKEN` の Header 検証（未設定 500 / 不一致 401） |
| T18 | 公開ステータス API の乱用 | installation 単位の簡易 Rate Limit（1 分 10 回）+ Cache-Control + ETag 相当 |
| T19 | 監査ログから本文が漏れる | `log_admin_audit` へ渡すのは public_id・状態・件数・**文字数**のみ。0028 の `assert_no_sensitive_text()` も併用 |
| T20 | 予定超過が自動解決されて実態と食い違う | 自動解決しない。`schedule_overdue` を記録して Ops へ表示するだけ |

---

## 3. 公開 Snapshot に入るもの / 入らないもの

入る:

```text
schemaVersion / snapshotVersion / generatedAt / overallStatus
components（内部Key・表示名・説明・影響度）
incidents（publicId・title・summary・severity・status・type・
           banner設定・version・componentKeys・公開Update・日時）
```

入らない:

```text
internal な Incident / internal_note / created_by / updated_by /
Admin ID / Audit 情報 / Secret / Ops URL / Ticket ID / User 情報 /
メールアドレス / Push Token
```

`component_key` は Snapshot に含まれるが、**アプリの画面には表示しない**
（並び替え・突合のみに使う）。

---

## 4. アプリ側の防御

- Snapshot は必ず `ServiceStatusSnapshot.tryParse()` を通す
  - `schemaVersion` が一致しなければ取り込まない
  - `public_id` の形式・重複を確認する
  - title / summary に HTML が混ざっていたら取り込まない
  - 未知の `status` は表示しない（勝手に「解決済み」へ丸めない）
  - Incident 100 件 / Update 1000 件を超えたら取り込まない
- 本文は `Text` で描画する（HTML を解釈しない・自動リンク化しない）
- バナーの遷移先はコード内の固定 Route のみ
- 端末保存は `ServiceStatusLocalDataSource` 経由のみ
  （UI から SharedPreferences を直接呼ばない）
- 閉じた告知は `public_id` + `version` で保存し、
  新しい公開更新が来たら再表示する

---

## 5. Ops 側の表示ルール

- 公開更新と内部メモは **別の入力欄・別の送信ボタン**
- 公開更新には「公開」、解決には「解決」、再発には「再発」の確認入力
- 状態の選択肢は許可された遷移だけ（最終判定は DB）
- 重大度・状態は色だけでなく必ずラベル文字を添える
- エラーは固定文言 + 短いコード（`OPS_INCIDENT_*`）のみ。
  例外本文・SQL・スタックトレースを出さない
- 管理者 ID の一覧を画面へ出さない

---

## 6. 残存リスク

| # | 内容 | 扱い |
| --- | --- | --- |
| K1 | Cron 未設定だと予定メンテナンスが自動で始まらない | 手動で状態を変えれば運用できる |
| K2 | Rate Limit はインスタンス内メモリ | 簡易対策。厳密な制御は後続 Phase |
| K3 | 外部監視サービス連携・自動障害検知は未実装 | 今回の範囲外 |
| K4 | 公開 Web ステータスページは無い | アプリ内のみ |
| K5 | 多言語対応なし | 日本語のみ |
| K6 | Edge Functions の CORS は `*` のまま | 既存方針どおり。公開情報のみを返す |
| K7 | Snapshot は Push されない（アプリが取りに行く） | 起動時・Home 初回・5 分間隔・手動更新 |

---

## 7. 未確認（コードでは完了にできない）

- 本番 Supabase への `0034` 適用
- `get-public-service-status` / `process-scheduled-incidents` のデプロイ
- `INCIDENT_CRON_TOKEN` の設定と Cron 稼働
- 実端末での Remote Status 取得・バナー表示・Dismiss
- Cloudflare Access
- Ops 本番 Hosting
