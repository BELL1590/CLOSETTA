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

`SUPABASE_URL` を渡さなければモックモードで起動し、サンプルの
クローゼット・天気・AIコーデが表示されます。UI確認に便利です。

```bash
flutter run
```

### 3. Supabase 接続で起動

```bash
# DBスキーマ適用
supabase db push

# Edge Functions デプロイ
supabase functions deploy ai-outfit ai-diagnosis ai-shopping-check \
  weather-fetch share-card-text log-event

# Edge Functions のシークレット（天気は Open-Meteo でキー不要）
supabase secrets set AI_PROVIDER=openai OPENAI_API_KEY=sk-...

# アプリ起動（環境変数を dart-define で注入）
flutter run \
  --dart-define=SUPABASE_URL=https://xxxx.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=eyxxxx
```

## 環境変数

| 変数 | 用途 | 注入方法 |
|------|------|----------|
| `SUPABASE_URL` | Supabase プロジェクト URL | `--dart-define` |
| `SUPABASE_ANON_KEY` | Supabase anon キー | `--dart-define` |
| `AI_PROVIDER` / `OPENAI_API_KEY` / `GEMINI_API_KEY` | Edge Functions 側 | `supabase secrets set` |

`.env.example` を参照。**AIキーはアプリ側に置かないこと。**

## 開発ロードマップ

- **Phase 1（今回）**: ディレクトリ土台 / モックUI / 画面遷移 / migration・Edge Functions雛形
- **Phase 2**: Supabase 実接続 / 画像アップロード / 認証フロー仕上げ
- **Phase 3**: AI実接続（OpenAI/Gemini）/ 出力検証 / 天気API連携
- **Phase 4**: RevenueCat 課金 / AdMob 広告 / 計測強化

## v1で実装しないもの

EC連携・WebView・外部販売リンク・フリマ投稿・アプリ内SNS・顔写真診断・
パーソナルカラー診断・バーチャル試着 等。詳細は `CLAUDE.md` を参照。
