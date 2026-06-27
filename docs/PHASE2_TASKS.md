# CLOSETTA Phase 2 タスク

Supabase DB・RLS・Storage・Edge Functions の詳細実装と、
Flutter 側 Repository / Model / 検証の接続準備。

## 作業一覧

- [x] migration を 0001-0004 に再編
  - [x] 0001 schema（NOT NULL厳密化・join系にcreated_at）
  - [x] 0002 RLS（標準/中間/weather/匿名計測）
  - [x] 0003 Storage バケットとポリシー
  - [x] 0004 trigger / function / index / item_wear_stats view
- [x] Edge Functions 共通 `_shared` 8ファイル
  - cors / auth / response / validation / supabaseAdmin /
    aiPrompt / aiOutputValidator / usageLogger
- [x] 6 Edge Functions をモック出力ファーストで実装
  - ai-outfit / ai-diagnosis / ai-shopping-check /
    weather-fetch / share-card-text / log-event
- [x] AI APIキーを Flutter に置かない構成（provider抽象・mock既定）
- [x] モデルに fromJson / toJson（AiSuggestion / ShareCard 追加）
- [x] Flutter 側 AIOutputValidator（登録外除外・score・URL/EC/禁止表現）
- [x] BillingLimitService（Free/Premium 制限）
- [x] .env.example 更新（SERVICE_ROLE_KEY / AI_PROVIDER / WEATHER_PROVIDER）
- [x] docs 更新（DB_SCHEMA / API_SPEC / RLS_POLICY / EDGE_FUNCTIONS / PHASE2_TASKS）

## 完了条件

- 0001〜0004 のマイグレーションが揃っている
- Edge Functions 共通ファイルと6関数がモックで動く構成
- AI APIキーを Flutter 側に置かない
- RLS でユーザーデータ分離が実装されている
- Repository が Supabase 接続前提（mock フォールバック付き）
- モデルに fromJson/toJson がある
- Free制限Service・AI出力検証Serviceがある
- docs 更新済み
- EC / WebView / フリマ / 顔写真診断 / パーソナルカラー診断が無い

## 次フェーズ（Phase 3）

- Flutter UI と Repository の接続（Supabase 実データ表示）
- Supabase Auth 連携・オンボーディング保存
- 服・小物登録の保存と Storage 画像アップロード
- Home / Closet の DB 表示
- AIOutfitScreen から Edge Function 呼び出し
- PurchaseMemo / ShareCard の保存、Paywall モック連携
