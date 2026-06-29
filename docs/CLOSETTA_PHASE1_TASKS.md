# CLOSETTA Phase 1 タスク一覧

オンライン Claude Code 上でコードベースの土台を作るフェーズ。
実行環境は未整備のため、実行確認は不要（モックUIで成立させる）。

## 実装タスク

- [x] CLAUDE.md / README.md / docs を作成
- [x] Flutter ディレクトリ構成（core/config/data/domain/features/shared）
- [x] AppTheme / AppColors / AppTextStyles（くすみピンク系）
- [x] go_router + route_names（5タブ BottomNavigation）
- [x] データモデル（user_profile, wardrobe_item, outfit, wear_log, weather_forecast,
      purchase_memo, ai_suggestion, share_card, credit_balance, user_location）
- [x] モックデータ（wardrobe 10点・さいたま市の天気・雨の日きれいめ通勤コーデ）
- [x] Repository 層（auth/user/wardrobe/outfit/weather/ai/purchase_memo/
      share_card/billing/analytics）— mock フォールバック対応
- [x] Service 層（ai_outfit/weather/billing_limit/credit/analytics）
- [x] 各画面のモックUI（Splash〜Settings の16画面）
- [x] 共通UI部品（app_button, app_card, app_text_field, app_empty_state,
      app_loading, app_chip, app_bottom_navigation, premium_badge）
- [x] Supabase migration（0001 スキーマ / 0002 RLS / 0003 Storage）
- [x] Edge Functions 雛形（ai-outfit ほか6種、入力検証・認証・ログ保存前提）
- [x] Free制限ロジック（plan: free/premium で制御）
- [x] AI出力スキーマ + Mock AI Service

## 完了条件

- Flutter のディレクトリ構成ができている
- 主要画面のモックUIができている
- BottomNavigationBar で画面遷移できる
- AppTheme が設定されている
- モックデータで Home / Closet / AIOutfit が表示できる
- migration（スキーマ / RLS / Storage）がある
- Edge Functions の雛形がある
- CLAUDE.md / README.md / docs がある
- EC連携・WebView・フリマ・顔写真診断が一切入っていない

## 次フェーズでやること

- Supabase 実接続（Auth / DB / Storage）
- 画像アップロード（圧縮・EXIF除去）
- AI 実接続（OpenAI / Gemini）と出力JSON検証の本番化
- 天気API（Open-Meteo）連携とキャッシュ
- RevenueCat 課金 / AdMob 広告の本番接続
- 計測イベントの拡充とダッシュボード
