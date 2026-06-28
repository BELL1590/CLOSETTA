# CLOSETTA QAチェックリスト（Phase 5 / 5.5）

ローカル/実機で確認する項目。✅=確認、⛔=NG、—=未確認。

## 自動検証（Phase 5.5 実施済み）
- ✅ `flutter pub get` 成功
- ✅ `flutter analyze` 0件
- ✅ `flutter test` 28/28（起動スモーク含む）
- — `flutter run` 実機（要 Android/iOS 環境）
- — Supabase 実接続（Auth/RLS/Storage/Edge Functions、要プロジェクト+CLI）

## 画面別

### Auth
- [ ] 新規登録 / ログイン / ログアウト
- [ ] エラー表示・ローディング表示
- [ ] currentUser / authStateChanges

### Onboarding
- [ ] 目的・スタイル・シーン・地域の保存
- [ ] users.onboarding_completed=true / user_locations 作成 / default_location_id 設定
- [ ] 保存後 Home へ遷移

### Home
- [ ] 天気カード / 登録数 / 小物数 / 未着用数 / AIクレジット
- [ ] 次にやることカード（0件→服 / 小物0→小物 / 3点+→AIコーデ）

### Closet / ItemForm / ItemDetail
- [ ] 一覧・カテゴリフィルタ・空状態CTA
- [ ] 服・小物登録・画像選択・Storageアップロード
- [ ] 必須（アイテム名・カテゴリ）バリデーション
- [ ] Free 30点制限 → Paywall
- [ ] 着用回数・最終着用日・1回あたりコスト表示
- [ ] 編集・アーカイブ・削除（確認ダイアログ）

### AI Outfit
- [ ] ai-outfit 呼び出し・結果表示
- [ ] **登録済みアイテムのみ表示**（登録外item_id除外）
- [ ] AIOutputValidator（URL/EC/禁止表現/score）
- [ ] 保存（outfits/outfit_items）→ 着用記録へ
- [ ] Free 1日1回 → Paywall → Reward広告モックで +1

### WearLog
- [ ] アイテム選択 / コーデから自動入力
- [ ] 保存 → 着用回数・最終着用日・コスパ反映

### PurchaseMemo
- [ ] 作成・編集・削除・ステータス変更
- [ ] 買い物前チェック（ai-shopping-check）結果表示
- [ ] 月5件制限 / 購入済み→クローゼット登録

### Diagnosis
- [ ] 簡易 / コスパ / 色バランス表示
- [ ] **パーソナルカラー断定表現が出ない**

### ShareCard
- [ ] 種類選択・プレビュー・投稿文生成・share_cards保存・OS共有
- [ ] **フリマ/販売用文言が出ない**

### Paywall
- [ ] 制限到達で表示・プラン表示・Reward導線・閉じる

## RLS
- [ ] 自分のデータのみ取得（他人不可視）
- [ ] 未ログインでユーザーデータ取得不可
- [ ] insert時 user_id = auth.uid()
- [ ] update/delete も本人のみ
- [ ] 中間（outfit_items/wear_log_items）親経由 / weather_forecasts 書込みservice_roleのみ

## Storage
- [ ] wardrobe-images / share-cards / avatars 存在
- [ ] 自分のフォルダ配下に保存・他人配下に保存不可
- [ ] image_url が wardrobe_items に保存

## Edge Functions
- [ ] ai-outfit / ai-diagnosis / ai-shopping-check / weather-fetch / share-card-text / log-event
- [ ] 401（未認証）/ 402（上限）/ 200（正常）

## Free制限
- [ ] 30点 / AI1日1回 / 診断月1 / 買い物前月1 / 共有月3 / メモ月5
- [ ] 到達でPaywall・Reward広告モックで解放

## セキュリティ
- [ ] Flutter に AI/ServiceRole/天気/課金キーが無い
- [ ] AI は Edge Functions 経由のみ
- [ ] EC/WebView/フリマ/顔診断/パーソナルカラー無し
