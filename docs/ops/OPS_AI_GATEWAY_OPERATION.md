# CLOSETTA AI Gateway 運用手順（OPS-6）

作成: Phase OPS-6

> **AI の API Key は Supabase Edge Secrets が正本。Ops / DB には保存しない。**
> **ルーティング変更は Secret の変更ではない。**
> **推定コストは実請求額ではない。**
> **Supabase 本番適用・Edge Deploy・実 AI 切り替えは未実施。**

---

## 1. 画面

| Route | 内容 | 必要 Permission |
| --- | --- | --- |
| `/ai` | 概要（Mode / Metrics / Health / 停止中の数） | `ai.read` |
| `/ai/features/:featureKey` | 機能詳細・Kill Switch・ルーティング変更・履歴 | `ai.read`（操作は `ai.route.write` 等） |
| `/ai/models` | Model カタログ・追加・状態変更・単価 | `ai.read`（操作は `ai.route.write` / `ai.cost.write`） |
| `/ai/health` | Health 実行履歴 | `ai.read` |
| `/ai/history` | ルーティング変更履歴 | `ai.read` |

すべて Lazy Load。UI の出し分けは補助であり、最終判定は DB（RLS / RPC）が行う。

---

## 2. Runtime Mode

| Mode | 挙動 |
| --- | --- |
| `enabled` | Provider を呼ぶ |
| `mock` | Provider を呼ばず固定のモック結果を返す（`ai_outfit` / `image_tagging` のみ） |
| `disabled` | Provider を呼ばない。**Credit 消費も画像送信もしない**。固定の一時停止エラー |

`disabled` はアプリ全体を止めない。アイテムの登録・編集・着用記録・FAQ・
問い合わせは通常どおり利用できる。

---

## 3. 日常運用

### 3.1 状況確認

1. `/ai` を開く
2. 各機能の Mode / 24 時間の Request / 成功率 / Fallback 率 / エラー率 /
   p50・p95 / Token / 推定コスト を見る
3. 取得に失敗したときは **0 ではなく「取得できませんでした」** が出る。
   0 と読み替えないこと

### 3.2 Health の確認

1. `/ai/features/:featureKey` を開く
2. 「メタデータを確認」… Models API で Model の存在と `generateContent` 対応を見る
3. 「スモークテストを実行」… 固定の最小プロンプトを 1 回だけ送る
   - 同じ Model は 5 分に 1 回まで
   - 管理者 1 人あたり 1 時間 30 回まで
   - **応答本文は保存もログ出力もしない**
4. 成功すると `verified_at` が更新される（これだけでは稼働可にならない）

送信するのは `featureKey` と `checkType` だけ。Model・API Key・Endpoint・
Prompt は送らない（Edge Function が DB から解決する）。

---

## 4. Model を増やす

1. `/ai/models` →「Model を追加」
2. Model Key と Capability を入力（**API Key / Endpoint の欄は無い**）
3. 追加された Model は必ず `未検証`・`選択不可`
4. `/ai/features/:featureKey` で **メタデータ確認 → スモークテスト** を成功させる
5. `/ai/models` →「Model の状態を変更」で `稼働可` + `選択可` にする
   - Health が成功していない Model は DB が拒否する
     （`OPS_AI_MODEL_NOT_VERIFIED`）

詳細は `OPS_AI_MODEL_CHANGE_RUNBOOK.md`。

---

## 5. ルーティングを切り替える

```text
候補選択 → メタデータ確認 → （任意）スモークテスト → 差分Preview → 「切替」 → Publish
```

1. `/ai/features/:featureKey` の「ルーティング変更」
2. 選べるのは **選択可 かつ 必要 Capability を満たす Model** だけ
   - `image_tagging` は `image_input` 必須
   - `trend_dictionary_update` は `grounding` 必須
3. 「差分を確認する」で before / after と問題コードを見る
4. 問題が無ければ理由・メモを入れ、確認欄に **`切替`** と入力
5. Publish すると `current_version` が +1 され、履歴に追記される

`enabled` へ切り替えるには Model が `active` かつ Health 成功済みである必要がある。

---

## 6. 元に戻す（Rollback）

1. 機能詳細の「設定履歴」から戻したい Version の「復元候補にする」
2. 確認欄に **`復元`** と入力
3. 実行すると **過去 Version は上書きされず、新しい Version として複製**される

Secret は Rollback 対象ではない。

---

## 7. AI を止める（Kill Switch）

### 7.1 機能ごとに止める

1. 機能詳細の「Kill Switch」
2. 停止理由を選ぶ（`provider_incident` / `cost_control` / `quality_issue` /
   `security_review` / `maintenance` / `manual_emergency`）
3. 確認欄に **`停止`** と入力
4. 実行すると Mode が `disabled` になり、Version と Audit が残る

### 7.2 再開する

1. 再開後の Mode（`稼働中` / `モック応答`）を選ぶ
2. 確認欄に **`再開`** と入力
3. `稼働中` にできるのは Model が公開可能なときだけ

### 7.3 すべて止める

**owner のみ**。詳細は `OPS_AI_KILL_SWITCH_RUNBOOK.md`。
確認入力は **`AI停止`**。

---

## 8. コスト

- 表示名は **`推定コスト`** で固定。「実請求額」「確定請求」とは書かない
- 推定コストは **単価・通貨・適用日・Token 数がすべて揃うときだけ**計算される
- 単価未設定の Model は **`推定コストを計算できません`** と表示される
- 単価は `/ai/models` の「単価を設定」から登録する
  - 単価・通貨・適用日・出典をすべて入力しないと保存できない
  - **推測値を入れないこと**

---

## 9. 障害・通知との連携

AI 画面から Incident の作成や Push の送信を **自動実行しない**。
用意してあるのは固定リンクだけ:

- 「障害情報を作成」→ `/incidents/new`
- 「通知センターを開く」→ `/notifications/new`

告知が必要なときは、既存の OPS-NOTIFY の手順（dryRun → テスト送信 →
二段階確認）を必ず通す。任意 URL は指定できない。

---

## 10. 保持期限

| 対象 | 期間 |
| --- | --- |
| Raw request logs | 30 日 |
| Health logs | 90 日 |
| Daily aggregates | 13 か月 |
| Route versions / Audit | **削除しない** |

Cron 用 Edge Function は `maintain-ai-ops-data`、Secret 名は
`AI_OPS_CRON_TOKEN`。**本番の Cron 設定は未実施。**

---

## 11. 未実施（コードでは完了扱いにできない）

- Supabase 本番への migration 0036 適用
- Edge Function の本番デプロイ（`ai-outfit` / `ai-image-tagging` /
  `update-trend-dictionary` / `ai-provider-health` / `maintain-ai-ops-data`）
- `AI_OPS_CRON_TOKEN` の設定と Cron 稼働
- Gemini 実 API での Health / Smoke Test
- Model の稼働可への昇格
- 単価の登録
- 実 AI ルーティング切り替えの確認
