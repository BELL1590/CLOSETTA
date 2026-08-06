# AI Model 変更 Runbook（OPS-6）

作成: Phase OPS-6

> **ルーティング変更は Secret の変更ではない。** API Key は Supabase Edge
> Secrets が正本で、この手順では一切触らない。
> **未検証の Model を稼働可にしない。**
> **Supabase 本番適用・Edge Deploy・実 AI 切り替えは未実施。**

---

## 0. 前提

- CLOSETTA Ops に AAL2（TOTP）でログインしている
- `ai.route.write` を持っている（Health 実行には `ai.health.run`）
- 単価を登録する場合は `ai.cost.write` を持っている

---

## 1. Model をカタログへ追加する

1. `/ai/models` を開く
2. 「Model を追加」に Model Key を入力する
   - 例: `gemini-2.5-flash`
   - Provider は `gemini` 固定
3. Capability を選ぶ
   - `text` … テキスト生成
   - `image_input` … 画像入力（`image_tagging` に必須）
   - `json_schema` … responseSchema 対応
   - `grounding` … 検索グラウンディング（`trend_dictionary_update` に必須）
4. 「未検証として登録する」

> 追加した Model は必ず **`未検証` / `選択不可`** になる。
> API Key や Endpoint の入力欄は存在しない。

---

## 2. Health を成功させる

1. `/ai/features/:featureKey` を開く
2. 「メタデータを確認」を実行する
   - Model の存在と `generateContent` 対応を確認する
   - 失敗理由は日本語で表示される（Provider の生メッセージは出さない）
3. 必要なら「スモークテストを実行」する
   - 固定の最小プロンプトを 1 回だけ送る
   - 同じ Model は **5 分に 1 回**まで
   - 管理者 1 人あたり **1 時間 30 回**まで
   - 応答本文は保存もログ出力もしない
4. 成功すると `verified_at` が更新される

> Health が成功していない Model は「稼働可」にできない。DB が
> `OPS_AI_MODEL_NOT_VERIFIED` で拒否する。

---

## 3. 稼働可へ昇格させる

1. `/ai/models` の「Model の状態を変更」
2. 対象 Model を選ぶ
3. Lifecycle に `稼働可` を選ぶ
4. 「ルーティングで選択できるようにする」にチェックを入れる
5. 「状態を更新する」

---

## 4. 単価を登録する（任意）

未登録でも運用できるが、その間は推定コストが計算されない
（画面に「推定コストを計算できません」と出る）。

1. `/ai/models` の「単価を設定」
2. 入力 100 万トークンあたりの単価（micros）
3. 出力 100 万トークンあたりの単価（micros）
4. 通貨・適用日時・出典
5. 「単価を保存する」

> **推測値を入れないこと。** Provider の公表価格を確認してから入力する。
> 単価・通貨・適用日・出典のいずれかが欠けると DB が
> `OPS_AI_PRICING_INCOMPLETE` で拒否する。
> ここで登録した単価は「推定コスト」の計算にだけ使う。実請求額ではない。

---

## 5. ルーティングを切り替える

```text
候補選択 → メタデータ確認 → （任意）スモークテスト → 差分Preview → 「切替」 → Publish
```

1. `/ai/features/:featureKey` の「ルーティング変更」
2. Mode を選ぶ（`稼働中` / `モック応答` / `停止中`）
3. Primary Model を選ぶ
   - 一覧に出るのは **選択可 かつ 必要 Capability を満たす** Model だけ
4. 必要なら Fallback を有効にして別 Model を選ぶ
   - Fallback は Primary と同じ Model にできない
   - `image_tagging` の Fallback も `image_input` が必須
5. タイムアウト（3000〜60000ms）と Provider 呼び出し上限（1〜2 回）を確認する
6. 「差分を確認する」を押す
7. 問題コードが出たら内容を直す（主なもの）

| 問題 | 意味 |
| --- | --- |
| `primary_not_publishable` | Primary が未検証 / 稼働可でない |
| `primary_missing_image_input` | Primary が画像入力に非対応 |
| `fallback_same_as_primary` | Fallback が Primary と同じ |
| `fallback_missing_image_input` | Fallback が画像入力に非対応 |
| `mock_not_supported` | この機能には安全なモックが無い |
| `timeout_out_of_range` | 3000〜60000ms の外 |
| `attempts_out_of_range` | 1〜2 回の外 |

8. 変更理由とメモ（任意・300 文字まで）を入れる
9. 確認欄に **`切替`** と入力する
10. 「切替を実行する」

Publish されると `current_version` が +1 され、履歴と監査ログに残る。

---

## 6. 元に戻す

1. 機能詳細の「設定履歴」で戻したい Version の「復元候補にする」
2. 確認欄に **`復元`** と入力
3. 「復元する」

> 過去の Version は上書きされない。復元内容が **新しい Version として
> 複製**される。Secret は復元対象ではない。

---

## 7. 切り替え後の確認

1. `/ai` で対象機能の Mode と Config バージョンを確認する
2. 実機で AI コーデ提案 / 画像タグ付けを 1 回試す
3. `/ai` の 24 時間メトリクスで成功率・Fallback 率・エラー率を見る
4. エラー率が高い場合は Kill Switch で停止するか、前の Version へ戻す
   （`OPS_AI_KILL_SWITCH_RUNBOOK.md`）

---

## 8. やらないこと

- API Key を Ops / DB に入力する
- 任意の Endpoint を指定する
- 未検証の Model を `稼働中` のルートへ載せる
- 推測した単価を登録する
- AI 画面から Incident や Push を自動送信する
- 過去の Version を書き換える

---

## 9. 未実施

この Runbook の手順は **本番でまだ実行していない**。
Supabase 本番への 0036 適用、Edge Function のデプロイ、
Gemini 実 API での Health / Smoke Test、実 AI ルーティング切り替えは未確認。
