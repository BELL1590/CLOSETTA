# CLOSETTA AI Gateway セキュリティ設計（OPS-6）

作成: Phase OPS-6

> **AI の API Key は Supabase Edge Secrets が正本。DB にも Ops にも保存しない。**
> **ルーティング変更は Secret の変更ではない。**
> **推定コストは実請求額ではない。**
> **Supabase 本番適用・Edge Deploy・実 AI 切り替えは未実施。**

このファイルに **API Key・Prompt・AI 出力・実 User ID を書かないこと。**

---

## 1. 守る資産

| # | 資産 | 影響 |
| --- | --- | --- |
| A1 | Gemini API Key | AI の不正利用・課金被害 |
| A2 | `TREND_UPDATE_ADMIN_TOKEN` / `AI_OPS_CRON_TOKEN` | 管理 Endpoint の不正実行 |
| A3 | 利用者の Prompt・入力メモ・シーン | 個人の嗜好・生活の推測 |
| A4 | 利用者の服の画像 | 個人の生活・所有物の推測 |
| A5 | AI 出力本文 | 利用者の状況の推測 |
| A6 | User ID / Item ID | 行動の追跡・突合 |
| A7 | AI クレジット残高 | 不正な消費・返却 |
| A8 | ルーティング設定 | 未検証 Model への誘導・コスト増 |
| A9 | 監査ログ | 事後追跡の不能化 |

---

## 2. 脅威と対策

| # | 脅威 | 対策 |
| --- | --- | --- |
| T1 | API Key が DB / Ops に置かれる | **Secret 用の列も入力欄も作らない**。Runtime Config も Secret を返さない |
| T2 | Ops から任意 Endpoint を叩かせる | Endpoint はコード内固定。Body で URL を受け取らない |
| T3 | Ops から任意 Prompt を送らせる | Smoke Test は固定の最小 Prompt。Body で Prompt を受け取らない |
| T4 | Ops から任意 Model を指定させる | Health は `featureKey` と `checkType` のみ受け取り、**Model は DB から解決** |
| T5 | Prompt / 画像 / 出力が運用ログへ残る | `ai_provider_request_logs` に **列そのものを作らない**。Edge も長さしかログしない |
| T6 | Request ID から利用者が特定される | `request_hash` は SHA-256 hex のみ（`^[0-9a-f]{64}$` の CHECK） |
| T7 | 停止中なのに Credit が減る | **disabled 判定を Credit 消費より前**に置く。Log にも `credit_consumed = false` |
| T8 | 停止中なのに画像が Provider へ送られる | **disabled 判定を画像送信より前**に置く（入力検証よりも前） |
| T9 | Fallback で Credit が二重消費される | Credit 消費は Attempt ループの **外**で 1 回だけ |
| T10 | Fallback が無限に走る | 401 / 403 / 入力 Validation / Credit / DB Error は Fallback しない。合計 **2 回**まで（`max_provider_attempts` の CHECK と Edge の `plan.slice(0, 2)`） |
| T11 | Runtime Config 取得失敗で Env へ勝手に流れる | **Env へ無条件 Fallback しない**。固定の一時停止エラーを返す |
| T12 | 未検証 Model が本番に載る | `ai_model_publishable()` が `verified_at` と lifecycle を要求。`enabled` 化・Publish の両方で検証 |
| T13 | 画像非対応 Model が画像タグ付けに載る | `ai_validate_route()` が `primary_missing_image_input` / `fallback_missing_image_input` を返す。Edge も実行時に Capability を確認 |
| T14 | Grounding 非対応 Model がトレンド調査に載る | Edge が `grounding` Capability を必須にして、無ければ `skipped` で終了 |
| T15 | Provider 失敗でトレンド辞書が消える | 失敗時は `failRun` で return。**delete するコードが無い**。既存 active も落とさない |
| T16 | 同時操作でルーティングが壊れる | `expected_version` による Optimistic Lock（不一致は 40001） |
| T17 | 過去 Version が改ざんされる | `ai_route_versions` は追記のみ。Rollback は **新 Version として複製** |
| T18 | Smoke Test が乱用される | 1 Model 5 分に 1 回 / 管理者 1 時間 30 回（DB 側で判定） |
| T19 | 一般管理者が全機能を止める | `disable_all_ops_ai_features` は **owner のみ**（Role を DB で確認） |
| T20 | Kill Switch でアプリ全体が止まる | 停止するのは AI 機能だけ。登録・編集・記録・FAQ・問い合わせは継続 |
| T21 | 停止が「クレジット不足」と誤解される | Flutter は `AiTemporarilyUnavailableError` を **`LimitReachedError` から独立**させ、Paywall へ誘導しない |
| T22 | Provider / Model / HTTP Status が利用者に見える | Flutter は固定文言だけを表示。`reason` は `debugPrint` 専用 |
| T23 | 推定コストが実請求額と誤解される | 表示名は「推定コスト」で固定。未設定時は「推定コストを計算できません」 |
| T24 | 推測した単価で誤ったコストが出る | 単価は all-or-nothing の CHECK。**Seed で価格を入れていない** |
| T25 | AI 障害から勝手に Push が飛ぶ | AI 画面から Incident 作成・Push 送信を自動実行しない。固定リンクのみ |
| T26 | 監査ログから Prompt / 出力が漏れる | Audit に渡すのは Feature / Provider / Model / Version / Mode / Reason / Status / Latency / Token 数 / Pricing 変更有無だけ |
| T27 | 生ログがブラウザから読まれる | `ai_provider_request_logs` に **SELECT ポリシーを作らない**。集計 RPC 経由のみ |
| T28 | Cron Endpoint が誰でも叩ける | `maintain-ai-ops-data` は `AI_OPS_CRON_TOKEN` 必須。未設定は fail-closed（500） |

---

## 3. 権限

すべて AAL2 必須（`has_admin_permission()` が判定する）。

| 操作 | Permission |
| --- | --- |
| 閲覧 | `ai.read` |
| ルーティング変更 / Kill Switch | `ai.route.write` |
| Health の metadata | `ai.read` または `ai.health.run` |
| Health の smoke_test | `ai.health.run` |
| 単価更新 | `ai.cost.write` |
| 全機能停止 | `ai.route.write` **かつ Role = owner** |

Role への割当（0036）:

- `owner` … すべて
- `operations_admin` … `ai.read` / `ai.route.write` / `ai.health.run`
- `support` … `ai.read`

---

## 4. Edge Function の処理順（不変）

```text
1. Auth
2. Runtime Config
3. disabled 判定          ← Credit 消費・画像送信より前
4. 入力 / 本人データ検証
5. Credit 処理            ← 1 リクエスト 1 回だけ
6. Primary 呼び出し
7. 出力検証
8. 必要時 Fallback        ← 対象エラーのみ・1 回だけ
9. Credit 返却            ← 全 Attempt 失敗時のみ
10. 安全な Request Log
11. 結果返却
```

### 4.1 Fallback 対象

```text
provider_429 / provider_5xx / provider_timeout
model_not_found / empty_response / invalid_response
```

### 4.2 Fallback しない

```text
provider_401 / provider_403 / provider_4xx
Auth Error / 入力 Validation / Credit 不足
User データ不足 / 画像形式不正 / DB Error
```

---

## 5. ログに書かないもの

Edge Function / DB / Ops / Flutter すべてで共通:

```text
API Key / JWT / service_role
Prompt 全文 / 調査メモ全文
画像 / base64 / signed URL
AI 出力本文
User ID / Item ID / Wardrobe ID
メールアドレス / IP
URL 全体（キーを含むため）
```

出してよいのは Provider 名・Model 名・理由コード・応答長・Token 数・
Latency・件数まで。

---

## 6. 未実施

- Supabase 本番への 0036 適用
- Edge Function の本番デプロイ
- `AI_OPS_CRON_TOKEN` の設定
- Gemini 実 API での Health / Smoke Test
- 実 AI ルーティング切り替えの確認
- 自動テストの実行
