# CLOSETTA ローカルセットアップ

開発者がローカル/実機で動かすための手順。

## 1. Flutter

```bash
flutter --version    # 3.29 以上
flutter doctor        # Android toolchain を緑に
flutter pub get
flutter analyze
flutter test
```

`flutter doctor` で Android が未整備なら、Android Studio + Android SDK +
（必要なら）NDK を入れる。Web/Windows ではなく **Android** を優先で整備する。

## 2. .env

リポジトリ同梱の `.env` は空（=モックモード）。実接続するなら値を入れる。

```env
SUPABASE_URL=https://xxxx.supabase.co
SUPABASE_ANON_KEY=eyxxxx
APP_ENV=development
```

> Flutter 側に Service Role / AI / 天気 / 課金の秘密鍵を置かない。

## 3. Supabase CLI

```bash
# プロジェクト作成済み前提
supabase login
supabase link --project-ref <ref>

# スキーマ適用（0001-0004）
supabase db push          # リモート
# もしくはローカル: supabase start && supabase db reset

# Edge Functions
supabase functions serve                 # ローカル
supabase functions deploy ai-outfit ai-diagnosis ai-shopping-check \
  weather-fetch share-card-text log-event

# シークレット（mock のままでも可）
supabase secrets set AI_PROVIDER=mock WEATHER_PROVIDER=mock
```

## 4. 起動

```bash
flutter devices
flutter run            # .env 設定済みなら Supabase 接続、空ならモック
```

## 5. モック ↔ 本番の切替

| 対象 | 変数 | 既定 | 本番候補 |
|---|---|---|---|
| AI | `AI_PROVIDER`（Edge secrets） | mock | openai / gemini |
| 天気 | `WEATHER_PROVIDER`（Edge secrets） | mock | open-meteo |
| 課金 | （アプリ・スタブ） | mock | revenuecat |
| 広告 | （アプリ・モック） | mock | admob |

Flutter は `.env` の `SUPABASE_URL` 有無で mock/実接続を自動判定する。

## 6. トラブルシュート

- 起動直後に落ちる：`.env` がアセット登録されているか（pubspec の `assets: - .env`）
- 画像が出ない：Storage バケットと RLS、署名URLの有効期限を確認
- Function 401：`Authorization` ヘッダ（ログイン状態）を確認
- Function 402：Free 制限到達（`limit_reached`）。Paywall で確認
