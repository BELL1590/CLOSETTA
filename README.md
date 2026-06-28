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
  weather-fetch share-card-text log-event

# Edge Functions のシークレット（AI_PROVIDER=mock のまま動作可）
supabase secrets set AI_PROVIDER=mock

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

### 本番接続前の注意

- AI / Service Role / 天気APIキーは **Flutter に置かない**（Edge Functions の secrets）
- AI は必ず Edge Functions 経由。RLS 前提で本人データのみ操作

## 開発ロードマップ

- **Phase 1**: ディレクトリ土台 / モックUI / 画面遷移 / migration・Edge Functions雛形
- **Phase 2**: DB・RLS・Storage・Edge Functions 詳細実装
- **Phase 3**: Flutter UI と Supabase 接続（dotenv / Auth / 保存 / Function呼び出し）
- **Phase 4（今回）**: v1 MVP 体験統合 / 診断・共有・課金モック / Unit Test
- **Phase 5**: 実機確認 / Provider 本番切替 / 課金・広告・画像生成の作り込み

## v1で実装しないもの

EC連携・WebView・外部販売リンク・フリマ投稿・アプリ内SNS・顔写真診断・
パーソナルカラー診断・バーチャル試着 等。詳細は `CLAUDE.md` を参照。
