# AI Kill Switch Runbook（OPS-6）

作成: Phase OPS-6

> **Kill Switch は AI 機能だけを止める。アプリ全体は止めない。**
> アイテムの登録・編集・着用記録・FAQ・問い合わせは通常どおり使える。
> **Incident 作成と Push 送信は自動実行しない。**
> **Supabase 本番適用・Edge Deploy・本番での Kill Switch 操作は未実施。**

---

## 0. どういうときに使うか

| 状況 | 理由コード |
| --- | --- |
| Provider 側の障害・レート制限が続く | `provider_incident` |
| 想定外のコスト増を止めたい | `cost_control` |
| 出力品質に問題がある | `quality_issue` |
| セキュリティ確認のため一時停止したい | `security_review` |
| 計画的なメンテナンス | `maintenance` |
| 上記に当てはまらない緊急停止 | `manual_emergency` |

---

## 1. 停止したときに起きること

| 対象 | 挙動 |
| --- | --- |
| AI コーデ提案 | Provider を呼ばない。**AI クレジットを消費しない**。固定文言を表示 |
| AI 画像タグ付け | **画像を Provider へ送らない**。手入力での登録・編集は継続できる |
| トレンド辞書更新 | 実行を `blocked` として記録する。**既存の辞書は消さない・変えない** |
| アイテム登録 / 編集 | 影響なし |
| 着用記録 | 影響なし |
| FAQ / 問い合わせ | 影響なし |
| 課金 / 購入復元 | 影響なし |

利用者に表示される文言（固定）:

```text
AI機能を一時的に利用できません。しばらくしてからもう一度お試しください。
```

**「クレジットが不足しています」とは表示しない。Paywall へも誘導しない。**
Provider 名・Model 名・HTTP ステータスも表示しない。

---

## 2. 機能ごとに止める

1. CLOSETTA Ops に AAL2 でログインする
2. `/ai` → 対象機能を開く
3. 「Kill Switch」の停止理由を選ぶ
4. 確認欄に **`停止`** と入力する
5. 「この機能の AI を停止する」

実行されると:

- Mode が `disabled` になる
- Config バージョンが +1 される
- `ai_route_versions` に `manual_disable` として履歴が残る
- 監査ログに `ai.feature_disabled` が記録される

> 他の担当者が同時に変更していた場合は Optimistic Lock により
> 「他の担当者がこの設定を更新しました」と表示される。
> 画面を読み込み直してからやり直す。

---

## 3. すべての AI 機能を止める

**owner だけが実行できる。** それ以外の Role は DB が拒否する。

1. 停止理由を選ぶ
2. 確認欄に **`AI停止`** と入力する
3. 実行する

すべての `disabled` でない機能が `disabled` になり、機能ごとに Version と
履歴が積まれる。監査ログには `ai.all_features_disabled` が 1 件記録される。

> ここでもアプリ全体は止まらない。止まるのは AI 機能だけ。

---

## 4. 再開する

1. 対象機能の「Kill Switch」を開く
2. 再開後の Mode を選ぶ
   - `稼働中` … Provider を呼ぶ
   - `モック応答` … Provider を呼ばず固定のモックを返す
     （`ai_outfit` / `image_tagging` のみ選べる）
3. 確認欄に **`再開`** と入力する
4. 「この機能の AI を再開する」

> `稼働中` にできるのは Model が **稼働可 かつ Health 成功済み**のときだけ。
> 満たしていないと `OPS_AI_ROUTE_INVALID` になる。その場合は
> `OPS_AI_MODEL_CHANGE_RUNBOOK.md` の手順で Health を成功させる。

---

## 5. 告知が必要なとき

**AI 画面から自動で Incident を作ったり Push を送ったりしない。**
必要と判断したら、担当者が明示的に実施する。

1. `/ai` の「障害情報を作成」→ `/incidents/new`
   - 公開 Update と内部メモを混ぜない
   - Public Snapshot に管理者情報を含めない
2. 通知が必要なら `/ai` の「通知センターを開く」→ `/notifications/new`
   - **dryRun → テスト送信 → 二段階確認** を必ず通す
   - 任意 URL は指定できない（遷移先は固定 Route のみ）

Critical な障害でもアプリ全体を操作不能にはしない。

---

## 6. 復旧後の確認

1. `/ai` で Mode と Config バージョンを確認する
2. 実機で AI コーデ提案を 1 回試す
3. 24 時間メトリクスで成功率・エラー率が戻っているか見る
4. 停止中に `blocked` になったトレンド辞書更新の Run を確認する
5. Incident を出していれば解消の Update を追加する（自動では出ない）

---

## 7. やらないこと

- Kill Switch でアプリ全体を止める
- 停止を「クレジット不足」として利用者に伝える
- 停止中に Paywall を出す
- Provider 名・Model 名・HTTP ステータスを利用者に見せる
- AI 画面から Incident / Push を自動実行する
- 確認入力を省略できるようにする

---

## 8. 未実施

本番の Supabase への 0036 適用、Edge Function のデプロイ、
本番環境での Kill Switch 操作はいずれも未実施。
検証環境で停止・再開を確認してから本番で使うこと。
