# CLOSETTA / クローゼッタ

クローゼット管理・AIコーデ提案・天気連動・買いすぎ防止アプリ（v1 MVP）。

手持ちの服・靴・バッグ・小物を登録すると、今日の天気に合わせて
**登録済みアイテムだけ**でAIがコーデを提案します。着用記録から
「1回あたり着用コスト」を可視化し、購入予定メモ・買い物前チェックで
買いすぎを防ぎます。

## 技術スタック

| 領域 | 採用技術 |
|------|----------|
| アプリ | Flutter / Dart（iOS / Android） |
| 状態管理 | Riverpod |
| ルーティング | go_router |
| 認証 | Supabase Auth |
| DB | Supabase PostgreSQL（Row Level Security） |
| ストレージ | Supabase Storage |
| サーバーレス | Supabase Edge Functions（Deno / TypeScript） |
| AI | OpenAI / Gemini（Edge Functions 経由で抽象化） |
| 課金 | RevenueCat（後で接続。v1はスタブ） |
| 広告 | AdMob（後で接続。v1はモック） |

> AIのAPIキーはアプリに埋め込まず、必ず Edge Functions 側から呼び出します。

## ディレクトリ構成

```text
lib/
  main.dart / app.dart
  config/        env.dart / feature_flags.dart
  core/          constants/ theme/ router/ utils/ errors/
  data/          models/ repositories/ datasources/(supabase, mock)
  domain/        services/
  features/      auth onboarding home closet item_form outfits ai_outfit
                 wear_log diagnosis purchase_memo share_card billing ads settings
  shared/widgets/  app_button app_card app_text_field ほか共通UI
supabase/
  migrations/    0001_initial_schema / 0002_rls_policies / 0003_storage_buckets
  functions/     ai-outfit ai-diagnosis ai-shopping-check weather-fetch
                 share-card-text log-event
docs/            開発仕様・タスク・API・DBスキーマ
```

## セットアップ

### 必要なもの

- Flutter SDK 3.29 以上
- （バックエンド利用時）Supabase CLI

### 1. 依存取得

```bash
flutter pub get
```

### 2. モックモードで起動（バックエンド不要）

`.env` の `SUPABASE_URL` が空ならモックモードで起動し、サンプルの
クローゼット・天気・AIコーデが表示されます。UI確認に便利です。
（`flutter_dotenv` が `.env` を読み込みます。空でもそのまま起動できます）

```bash
flutter run
```

### 3. Supabase 接続で起動

```bash
# .env に接続情報を設定（anon key はクライアント公開前提）
#   SUPABASE_URL=https://xxxx.supabase.co
#   SUPABASE_ANON_KEY=eyxxxx

# DBスキーマ適用（0001〜0004）
supabase db push

# Edge Functions デプロイ
supabase functions deploy ai-outfit ai-diagnosis ai-shopping-check \
  weather-fetch get-weather share-card-text log-event

# Edge Functions のシークレット（AI_PROVIDER=mock のまま動作可）
supabase secrets set AI_PROVIDER=mock

# 実天気（WeatherAPI.com）。キーは Edge Function 側 secret（Flutterには置かない）
supabase secrets set WEATHERAPI_KEY=xxxxxxxxxxxxxxxx

# アプリ起動（.env を読み込む）
flutter run
```

## 環境変数

Flutter は `.env`（`flutter_dotenv`）から読み込みます。`--dart-define` も
フォールバックとして利用できます。**Service Role / AI キーは Flutter に置かない。**

| 変数 | 用途 | 場所 |
|------|------|------|
| `SUPABASE_URL` | Supabase プロジェクト URL | Flutter `.env` |
| `SUPABASE_ANON_KEY` | Supabase anon キー（公開前提） | Flutter `.env` |
| `APP_ENV` | 環境名 | Flutter `.env` |
| `SUPABASE_SERVICE_ROLE_KEY` / `OPENAI_API_KEY` 等 | サーバー専用 | `supabase secrets set` |
| `AI_PROVIDER` / `OPENAI_API_KEY` / `GEMINI_API_KEY` | Edge Functions 側 | `supabase secrets set` |

`.env.example` を参照。**AIキーはアプリ側に置かないこと。**

## Phase 4 でできること

- 新規登録 → オンボーディング → 服・小物登録 → AIコーデ提案 → 保存 →
  着用記録 → コスパ表示 → 簡易/コスパ/色バランス診断 → 購入予定メモ →
  買い物前チェック → 購入済み→クローゼット登録 → SNS共有カード →
  Free制限 → Paywall → Reward広告モックで一時解放
- AI出力検証（登録外item_id除外・URL/ECワード/禁止表現・score範囲）
- Unit Test（`flutter test`）：コスパ計算 / AI出力検証 / Free制限

### 既知の未実装（モック）

- 実AI（`AI_PROVIDER=mock`）/ 天気（`WEATHER_PROVIDER=mock`）
- RevenueCat 課金（plan はスタブ切替）/ AdMob 広告（視聴成功はモック）
- 共有カード画像生成は screenshot ベース（テンプレは簡易）
- 画像圧縮・EXIF除去は `image_utils` の TODO

### Analytics（MVPは無効）

- MVPでは analytics 用 Edge Function（`log-event`）は **未Deploy・未使用**。
  `app_open` 等のイベント送信は no-op（`kAnalyticsEnabled = false`）で、404ログは出ません。
- `AnalyticsService.log(...)` の呼び出し元はそのまま。内部で Edge Function を呼ばないだけ。
- 将来 PostHog / Firebase / Supabase events 等を導入する場合は
  `lib/data/repositories/analytics_repository.dart` の `kAnalyticsEnabled` を true にし、
  `logEvent` の送信処理を差し替える。`app_open` Edge Function は Deploy 不要。

### 本番接続前の注意

- AI / Service Role / 天気APIキーは **Flutter に置かない**（Edge Functions の secrets）
- AI は必ず Edge Functions 経由。RLS 前提で本人データのみ操作

## ⚠️ Supabase スキーマの適用（必須）

migration を作成しただけでは Cloud に反映されません。`public.users` が無い場合は
**`supabase db push`**（または SQL Editor で `0001→0006` を順に実行）で適用してください。
画像保存（private bucket `wardrobe-images` + signed URL）は `0006` で整います。
詳細・既存ユーザー補完SQLは `docs/SUPABASE_APPLY.md`。

## 画像入力（写真選択＋カメラ撮影）の権限

アイテム登録/編集の画像追加は「写真から選ぶ」「カメラで撮る」に対応（`image_picker`）。
ネイティブプロジェクト（`android/` `ios/`）は `flutter create .` で生成後、
カメラ撮影を使うため以下を追加してください（本リポジトリには native フォルダ未生成）。

- Android: `android/app/src/main/AndroidManifest.xml`
  ```xml
  <uses-permission android:name="android.permission.CAMERA" />
  ```
- iOS: `ios/Runner/Info.plist`
  ```xml
  <key>NSCameraUsageDescription</key><string>服・小物の撮影に使用します</string>
  <key>NSPhotoLibraryUsageDescription</key><string>服・小物の写真選択に使用します</string>
  ```

権限拒否・カメラ起動失敗時はクラッシュせず、設定確認を促すメッセージを表示します。

表示は高速化のため、一覧は `thumbnail_storage_path` を優先、signed URL は storagePath 単位で
キャッシュ（TTL約23時間 / 署名期限24時間）、`CachedNetworkImage` の cacheKey も storagePath。
登録/更新直後は一時ローカルプレビューで即表示し、画像削除/変更時にキャッシュを破棄します。

## 起動フロー（Phase 5.6：Auth必須）

v1は通常起動で**ログイン必須**です。

```text
判定中            → Splash（ローディング）
未ログイン        → AuthScreen
ログイン済み+未オンボ → OnboardingScreen
ログイン済み+完了  → HomeScreen
```

- Supabase の currentSession を正とし、未ログインでは保護ルート（Home/Closet/Settings等）へ入れません（Router redirect でガード）。
- モック自動ログインは **dev/test 専用**。オフラインでUI全体をデモするには：

```bash
# Supabase 未設定でも mock 認証済みで起動（dev/demo 用。本番では使わない）
flutter run --dart-define=USE_MOCK_AUTH=true
```

実機で実際にログインする場合は `.env` に `SUPABASE_URL` / `SUPABASE_ANON_KEY` を設定してください。

## 実行確認済み（Phase 5.5）

Flutter 3.44.4 / Dart 3.12.2（Ubuntu 24.04, ヘッドレス）で検証：

| コマンド | 結果 |
|---|---|
| `flutter pub get` | 成功 |
| `flutter analyze` | **No issues found!**（0件） |
| `flutter test` | **28/28 passed**（ユニット27 + 起動スモーク1） |
| `flutter run` | 実機/エミュレータ要（本環境は未実施）。起動はスモークテストで確認 |

詳細は `docs/PHASE5_5_QA_RESULT.md`。既知の未実装は同 docs / 下記参照。

## Phase 5：ローカル/実機での起動確認

詳細は `docs/LOCAL_SETUP.md` / `docs/QA_CHECKLIST.md` / `docs/RELEASE_PREP.md`。

```bash
flutter pub get
flutter analyze
flutter test            # test/services の Unit Test
flutter run             # .env 空ならモック、設定済みなら Supabase 接続
```

Supabase 側：

```bash
supabase db push        # 0001-0004 適用
supabase functions deploy ai-outfit ai-diagnosis ai-shopping-check \
  weather-fetch share-card-text log-event
supabase secrets set AI_PROVIDER=mock WEATHER_PROVIDER=mock
```

### 本番公開前に必要な作業（要約）

- 利用規約・プライバシーポリシー本文（位置情報は市区町村レベルのみ・顔写真診断なし）
- RevenueCat / AdMob / AI / 天気 API の本番接続（キーは Edge Functions secrets）
- 画像の圧縮・EXIF位置情報削除の本実装（`image_utils` の TODO）
- ストア素材（スクリーンショット・説明文）、クローズドテスト

## 開発ロードマップ

- **Phase 1**: ディレクトリ土台 / モックUI / 画面遷移 / migration・Edge Functions雛形
- **Phase 2**: DB・RLS・Storage・Edge Functions 詳細実装
- **Phase 3**: Flutter UI と Supabase 接続（dotenv / Auth / 保存 / Function呼び出し）
- **Phase 4**: v1 MVP 体験統合 / 診断・共有・課金モック / Unit Test
- **Phase 5（今回）**: 起動確認準備 / pubspec整理 / テスト追加 / QA・セットアップ・リリース準備docs
- **Phase 6**: Provider 本番切替 / 課金・広告・画像生成・規約 / ストア申請準備

## v1で実装しないもの

EC連携・WebView・外部販売リンク・フリマ投稿・アプリ内SNS・顔写真診断・
パーソナルカラー診断・バーチャル試着 等。詳細は `CLAUDE.md` を参照。
