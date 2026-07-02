# CLAUDE.md

このファイルは、Claude Code が CLOSETTA リポジトリで作業する際の指針です。

## サービス概要

**CLOSETTA / クローゼッタ** は、クローゼット管理・AIコーデ提案・天気連動・買いすぎ防止アプリです。
登録した手持ちアイテムだけを使い、天気に合わせた今日のコーデをAIが提案します。
着用記録から「1回あたり着用コスト」を可視化し、購入予定メモ・買い物前チェックで買いすぎを防ぎます。

- アプリ: Flutter / Dart（iOS / Android）
- 状態管理: Riverpod
- バックエンド: Supabase（Auth / PostgreSQL / Storage / Edge Functions / RLS）
- AI: Supabase Edge Functions 経由（OpenAI / Gemini を抽象化）

## 実装すること（v1 MVP）

- 服・靴・バッグ・小物の登録（写真・金額・天候タグ）
- 地域設定 / 天気・気温連動コーデ
- AIコーデ提案（**登録済みアイテムのみ**）
- 着用記録 / 購入金額管理 / 1回あたり着用コスト表示
- 購入予定メモ / 買い物前チェック / 簡易クローゼット診断
- SNS共有カード（画像保存・OS共有）
- Free制限 / Premium誘導 / AIクレジット管理
- Supabase連携前提のDB設計・Edge Functions前提のAI呼び出し

## 絶対に実装しないこと（v1禁止事項）

- EC連携 / WebView / アプリ内ブラウザ / 外部販売サイトリンク
- Amazon・楽天・Yahoo!・ZOZO等の商品リンク
- 購入アフィリエイト / 買取アフィリエイト
- フリマ投稿 / フリマ出品文生成 / 販売用カード生成
- アプリ内SNS / ユーザー同士の売買 / スタイリスト相談
- 顔写真診断 / パーソナルカラー診断 / バーチャル試着 / 高品質AI画像生成

> これらは `lib/config/feature_flags.dart` で無効化されています。誤って有効化しないこと。

## 必ず守る技術ルール

1. **AI APIキーを Flutter アプリに置かない。** AI呼び出しは必ず Supabase Edge Functions 側で行う。
2. **Supabase RLS を必須にする。** 全ユーザー系テーブルで有効化し、`auth.uid() = user_id` で分離する。
3. **WebView を実装しない。** 外部サイト遷移は OS の共有シートのみ。
4. **EC連携を実装しない。** 商品リンク・購入導線を一切作らない。
5. **顔写真診断を実装しない。** 画像は服・小物の記録用途のみ。EXIF位置情報は削除前提。
6. **AIコーデ提案には、ユーザーが登録済みの服だけを使う。** 出力JSONを検証し、登録外 item_id は除外してから表示する。
7. AI出力では「似合わない」「太って見える」等、体型・容姿を否定する表現を禁止する。

## ディレクトリ要点

- `lib/core/` 定数・テーマ・ルーティング・ユーティリティ・エラー
- `lib/config/` 環境変数・機能フラグ
- `lib/data/` models / repositories / datasources(supabase, mock)
- `lib/domain/services/` ビジネスロジック（AIコーデ・天気・課金制限・クレジット・計測）
- `lib/features/` 画面（各 `screens/` と `widgets/`）
- `lib/shared/widgets/` 共通UI部品 / `lib/shared/data/` マスタ（カテゴリ taxonomy・市区町村）
- `lib/core/theme/` ColorTokens（テーマカラー5色）・DesignTokens・テーマ構築
- `supabase/migrations/` スキーマ・RLS・Storage（**連番追加・冪等に書く**）
- `supabase/functions/` Edge Functions（Dashboard デプロイ関数は単一ファイル）
- `.claude/skills/` 開発スキル（CLOSETTA固有 + vendored Matt Pocock skills。`README.md` 参照）

## モックモード

`SUPABASE_URL` 未設定時はモックモードで起動し、`lib/data/datasources/mock/mock_data.dart`
のデータで Home / Closet / AIコーデ等を表示できる。ローカルでのUI確認に使う。
