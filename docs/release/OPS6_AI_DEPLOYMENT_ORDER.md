# OPS-6 AI の安全な Deploy 順序（OPS-7 §1）

作成: Phase OPS-7

> **未検証 Model を新しい Route へ切り替えない。**
> **本番適用・Edge Deploy・実 AI 切り替えは未実施。**

---

## なぜ順序が必要か

migration `0036_ops_ai_gateway.sql` は、既存 Route を `enabled` のまま
取り込み、Model Catalog を `unverified` / `is_selectable = false` で
Seed している。

これは **migration だけで既存の AI を止めないための初期 Import** であり、
「新しい Route へ切り替えるときの検証要件」とは別のもの。

つまり:

- 0036 を当てただけでは AI は止まらない（既存 Model のまま動く）
- ただし **その Model はまだ Health を通していない**
- だから **Health を先に用意して、成功を確認してから昇格する**

---

## 順序（Release Checklist の AI カテゴリと同じ）

```text
1. migration 0036 を適用する
2. ai-provider-health だけを先行 Deploy する
3. 現在 Model の Metadata Health / Smoke Test を実施する
4. 確認済み Model だけを active / selectable へ昇格する
5. ai-outfit / ai-image-tagging / update-trend-dictionary を Deploy する
6. Runtime Config / Fallback / Kill Switch を Staging で確認する
7. maintain-ai-ops-data を Deploy する
8. AI_OPS_CRON_TOKEN と Cron を設定する
```

---

## 各手順の詳細

### 1. migration 0036 を適用する

- `ai_model_catalog` に 3 Model が `unverified` / 選択不可 / 単価未設定で入る
- `ai_feature_routes` に既存の Env 既定が `enabled` で入る
- **この時点で AI の挙動は変わらない**

### 2. `ai-provider-health` だけを先行 Deploy する

- AI 実行 Function より **先に** Health を用意する
- これを先にしないと、Model の状態を確認する手段が無いまま
  実行 Function を差し替えることになる
- Verify JWT は ON

### 3. Model の Health を確認する

1. Ops の `/ai/features/:featureKey` を開く
2. 「メタデータを確認」を実行する
3. 必要なら「スモークテストを実行」する
   - 同じ Model は 5 分に 1 回まで
   - 固定の最小プロンプトのみ。応答本文は保存しない
4. 成功すると `verified_at` が入る

### 4. 確認済み Model だけを昇格する

1. `/ai/models` の「Model の状態を変更」
2. Lifecycle を `稼働可` にし、「選択できるようにする」にチェック
3. Health 未成功の Model は DB が `OPS_AI_MODEL_NOT_VERIFIED` で拒否する

> **未検証 Model を新しい Route へ切り替えない。**

### 5. AI 実行 Function を Deploy する

- `ai-outfit`
- `ai-image-tagging`
- `update-trend-dictionary`

いずれも Runtime Config を前段に持つ版へ差し替わる。
Runtime Config が取れないときは Env へ Fallback せず、
固定の一時停止エラーを返す。

### 6. Staging で確認する

- Runtime Config が読めること
- disabled にすると Credit を消費せず、画像も送らないこと
- Fallback が対象エラーでだけ動くこと（401 / 403 では動かないこと）
- Kill Switch が **AI だけ**を止め、アプリ全体を止めないこと

### 7. `maintain-ai-ops-data` を Deploy する

- Verify JWT は OFF（Cron 用 Secret Header で保護）

### 8. `AI_OPS_CRON_TOKEN` と Cron を設定する

- 値そのものは Checklist にも Docs にも書かない
- 設定済みかどうかだけを記録する

---

## Rollback

| 状況 | 対応 |
| --- | --- |
| Health が失敗する | 昇格しない。既存 Model のまま止める |
| 実行 Function に問題がある | 前の版へ戻す。必要なら Kill Switch で AI だけ止める |
| Route 切り替えに問題がある | `/ai/features/:featureKey` の「設定履歴」から復元する（新 Version として複製される） |

詳細は `ROLLBACK_RUNBOOK.md` と
`../ops/OPS_AI_KILL_SWITCH_RUNBOOK.md`。

---

## 未実施

この順序は本番でまだ 1 度も実行していない。
0036 の本番適用、AI Edge Function のデプロイ、
Gemini 実 API での Health / Smoke Test、実 AI ルーティング切り替えは
いずれも未確認。
