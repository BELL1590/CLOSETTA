# CLOSETTA テスト計画

## Unit Test（実装済み）

`test/services/`

| ファイル | 対象 | 観点 |
|---|---|---|
| cost_per_wear_utils_test | CostPerWearUtils | price=null / wear=0 / 計算 / 丸め / 円表示 |
| ai_output_validator_test | AiOutputValidator | 正常 / 登録外item_id / URL / ECワード / score範囲 / 空items / フィルタ |
| billing_limit_service_test | BillingLimitService | Free30点 / Premium無制限 / 月次上限 / AI日次上限 |

実行：

```bash
flutter test
```

## 手動テスト項目（ローカル環境ができたら）

### Auth / Onboarding
- 新規登録 → users 行作成 → Onboarding → Home 遷移
- ログイン / ログアウト
- 目的・スタイル・地域の保存

### Closet / ItemForm / ItemDetail
- 服・小物登録（写真あり/なし）
- 一覧・カテゴリフィルタ・空状態CTA
- 詳細表示・編集・アーカイブ・削除（確認ダイアログ）
- 着用回数・最終着用日・1回あたりコスト表示

### AI Outfit
- 提案生成（登録済みアイテムだけ表示）
- 天気ポイント表示・出力検証（登録外item_id除外）
- 保存 → 着用記録へ送る → 共有

### WearLog
- 着用記録保存 → 着用回数・コスパ反映
- コーデからの引き継ぎ（item_ids 自動選択）

### Diagnosis
- 簡易 / コスパ / 色バランス表示
- パーソナルカラー表現が出ないこと

### Purchase Memo
- 作成 / ステータス変更 / 買い物前チェック
- 購入済み → クローゼット登録（prefill）

### Share Card
- プレビュー表示・投稿文生成・share_cards 保存・OS共有

### Free制限 / 課金
- 30点登録制限 → Paywall
- AI提案回数制限 → Paywall / Reward広告モックで解放
- Premium スタブ切替で制限緩和

## 後で実機確認する項目

- 画像アップロード（圧縮・EXIF除去の本実装後）
- 共有シートの各SNS連携
- 実AI（AI_PROVIDER=openai/gemini）での出力検証
- 天気（WEATHER_PROVIDER=open-meteo）
- RevenueCat / AdMob 本番
