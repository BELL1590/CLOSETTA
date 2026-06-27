# CLOSETTA Phase 3 タスク

Flutter UI と Supabase（DB / Auth / Storage / Edge Functions）の接続。
RevenueCat / AdMob / 実AI / 天気API はモックのまま、境界を明確にして後で差し替え可能にする。

## 実装タスク

- [x] 初期化を flutter_dotenv へ（`.env` 未設定なら mock 起動）
- [x] AuthRepository（currentUser / authStateChanges / signIn / signUp / signOut / resetPassword）
- [x] UserRepository（getCurrentUserProfile / createUserProfileIfNeeded /
      createCreditBalanceIfNeeded / getCreditBalance / updateUserProfile / updatePlanMock）
- [x] Auth → users 行作成（トリガ + フォールバック）
- [x] Onboarding 保存（users / user_locations / default_location_id）
- [x] WardrobeRepository（CRUD / count / countAccessories / getUnderusedItems /
      uploadItemImage）
- [x] Storage 画像アップロード（`wardrobe-images/{user_id}/{item_id}.jpg`、圧縮/EXIF除去はスタブ）
- [x] ItemForm 保存 / ItemDetail 表示・編集・アーカイブ・削除（確認ダイアログ）
- [x] Closet 実データ表示・カテゴリフィルタ・空状態CTA
- [x] WearLog 保存 → 着用回数・最終着用日・1回あたりコスト反映
- [x] WeatherRepository + weather-fetch Function → WeatherCard
- [x] Home 実データ（天気 / 点数 / 小物数 / 未着用 / クレジット / Premium誘導）
- [x] AIRepository（generateOutfit / generateDiagnosis / runShoppingCheck / generateShareCardText）
- [x] AIOutfit → ai-outfit、出力検証（登録外item_id除外・URL/EC/禁止表現・score）、outfits 保存
- [x] PurchaseMemo 作成・一覧・買い物前チェック（ai-shopping-check）
- [x] Diagnosis（simple_closet / 金額 / コスパ / 色バランス）
- [x] ShareCard 投稿文生成 + share_cards 保存 + OS共有
- [x] BillingLimitService（Free/Premium 判定）→ Paywall 遷移
- [x] Reward 広告モック（reward_credits / ad_events / feature_usage_logs）
- [x] AnalyticsRepository（logEvent / logFeatureUsage / logAdEvent）
- [x] Settings（plan / 地域 / 天気連動 / 通知UI / 規約・プライバシー placeholder / ログアウト）
- [x] エラー / ローディング / 空状態の共通表示
- [x] docs / README 更新

## 完了条件（§35 抜粋）

- Supabase 初期化が Flutter に入っている（dotenv）
- Auth で登録・ログイン・ログアウトできる
- users / user_locations を保存できる
- Home / Closet / ItemDetail が実データ表示
- ItemForm 保存 + Storage アップロード
- WearLog 保存と着用回数・コスト表示
- weather-fetch / ai-outfit / ai-shopping-check / ai-diagnosis を呼べる
- AI提案を outfits / outfit_items に保存
- Free制限判定 → Paywall、Reward広告モック
- analytics_events / feature_usage_logs / ad_events 保存
- EC / WebView / フリマ / 顔写真診断 / パーソナルカラー診断が無い

## 次フェーズ（Phase 4）に残すもの

- 共有カード画像生成の本実装
- 画像圧縮・EXIF除去の本実装（image_utils の TODO）
- RevenueCat / AdMob / 実AI / 天気API の本番接続準備
- 利用規約・プライバシーの外部ブラウザ起動（url_launcher、WebViewは使わない）
- テスト・実機動作確認
