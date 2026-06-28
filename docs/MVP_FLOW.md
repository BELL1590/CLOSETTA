# CLOSETTA v1 MVP フロー

## 新規ユーザーの基本導線

```text
Splash → Auth(新規登録) → Onboarding(目的/スタイル/シーン/地域) → Home
  → 服を追加 → 小物を追加
  → AIコーデ提案(ai-outfit) → 保存(outfits/outfit_items)
  → 今日着た服として記録(wear_logs/wear_log_items)
  → 着用回数・最終着用日・1回あたりコスト反映
  → 購入予定メモ → 買い物前チェック(ai-shopping-check)
  → 簡易診断(ai-diagnosis) → SNS共有カード(share-card-text → share_cards)
  → Free制限到達 → Paywall → Reward広告モックで一時解放
```

## Home の次アクション分岐（§6.2）

| 状態 | メッセージ | CTA |
|---|---|---|
| 登録0件 | まずはよく着る服を3点登録しましょう | 服を登録する |
| 服あり・小物0件 | 靴やバッグを登録すると、天気に合う提案がしやすくなります | 小物を登録する |
| 服3点+小物1点+ | 今日の天気に合わせてコーデを作れます | AIコーデを作る |

## Free制限到達時の分岐

| 操作 | 制限(Free) | 到達時 |
|---|---|---|
| 服・小物登録 | 30点 | Paywall（登録上限） |
| AIコーデ提案 | 1日1回 | Paywall（広告で+1可・最大3回） |
| 簡易診断 | 月1回 | Paywall |
| 買い物前チェック | 月1回 | Paywall |
| SNS共有カード | 月3回 | Paywall |
| 購入予定メモ | 月5件 | Paywall |

Premium は `users.plan='premium'` で緩和。広告非表示。

## 画面遷移（主要）

```text
Home ─ AIコーデ ─ 保存 ─ OutfitDetail ─ 着用記録(WearLog)
Closet ─ ItemForm ─ ItemDetail(編集/アーカイブ/削除/着用記録)
Diagnosis ─ DiagnosisResult(simple/cost/color)
PurchaseMemo ─ Form / 買い物前チェック結果 / 購入済み→クローゼット登録
ShareCard ─ プレビュー ─ OS共有
任意の上限 ─ Paywall ─ Reward広告モック
```
