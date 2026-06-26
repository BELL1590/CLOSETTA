# CLOSETTA / クローゼッタ (v1 MVP)

クローゼット管理・AIコーデ提案アプリ。Flutter + Supabase で実装した v1 MVP です。

## 概要

登録した手持ちの服・小物だけを使って、天気に合わせた今日のコーデをAIが提案します。
着用記録からコスパ（1回あたり着用コスト）を可視化し、買いすぎ防止までを支援します。

```
ユーザー登録 → 地域設定 → 服・小物を登録 → 今日の天気 →
AIコーデ提案（登録済みのみ）→ 着用記録 → コスパ確認 →
SNS共有カード → Free制限到達で課金/広告へ誘導
```

## 技術スタック

- **アプリ**: Flutter / Dart（iOS / Android）
- **状態管理**: Riverpod / ルーティング: go_router
- **バックエンド**: Supabase（PostgreSQL / Auth / Storage / Edge Functions / RLS）
- **AI**: Edge Functions 経由で AI Router（OpenAI / Gemini / Mock を抽象化）
- **課金**: RevenueCat 前提（v1 はスタブ）
- **広告**: AdMob 前提（v1 はリワード視聴をモック）

> AI の API キーはアプリに埋め込まず、必ず Edge Functions 側から呼び出します。

## ディレクトリ

```
lib/
  config/        env / feature_flags（v1禁止機能はフラグで無効化）
  core/          theme / routing / constants / providers
  data/          models / repositories / datasources(supabase)
  domain/        services（analytics / ads）
  features/      auth / onboarding / home / closet / item_form /
                 ai_outfit / outfits / weather / wear_log /
                 diagnosis / purchase_memo / share_card / billing / settings
  shared/        共通ウィジェット
supabase/
  migrations/    スキーマ・RLS・Storage・ヘルパー
  functions/     ai-outfit / ai-diagnosis / ai-shopping-check /
                 weather-fetch / share-card-text / log-event / _shared
```

## セットアップ

### 1. Supabase

```bash
supabase start                 # ローカル or リモートプロジェクト
supabase db push               # supabase/migrations を適用
supabase functions deploy ai-outfit ai-diagnosis ai-shopping-check \
  weather-fetch share-card-text log-event

# Edge Functions のシークレット
supabase secrets set AI_PROVIDER=openai OPENAI_API_KEY=sk-...
# 天気は Open-Meteo（APIキー不要）
```

### 2. Flutter

```bash
flutter pub get
flutter run \
  --dart-define=SUPABASE_URL=https://xxxx.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=eyxxxx
```

`SUPABASE_URL` 未設定でもモックモードで UI を確認できます
（天気はモック、保存系は無効）。

## v1 の主な受け入れ条件

- ユーザー登録／ログイン／RLS によるユーザー分離
- 地域設定・天気カード表示
- 服・小物の写真付き登録（Free 30 点制限）
- 登録済みアイテムだけで AI コーデ提案（存在しない item_id は表示しない）
- 雨の日は雨具・防水靴・傘を優先
- 着用記録 → 着用回数・1回あたりコスト更新
- 購入予定メモ・買い物前チェック
- SNS 共有カード（フリマ／販売機能は実装しない）
- Free 制限到達で Paywall／広告視聴モックで一時解放
- 主要イベントの DB 記録

## v1 で実装しない（禁止事項）

EC連携 / WebView / 外部ECリンク / フリマ投稿 / アプリ内SNS /
顔写真診断 / パーソナルカラー / バーチャル試着 / Premium Plus 等。
`lib/config/feature_flags.dart` で無効化しています。
