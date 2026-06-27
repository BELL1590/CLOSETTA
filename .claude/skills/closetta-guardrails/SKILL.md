---
name: closetta-guardrails
description: CLOSETTA v1の禁止事項（EC連携・WebView・フリマ・顔写真診断・パーソナルカラー等）を実装に混入させないためのガードレール。新機能の追加・コードレビュー・AIプロンプト変更時に必ず確認する。
---

# CLOSETTA Guardrails Skill

CLAUDE.md の禁止事項を守るためのチェックスキル。**実装前と実装後に必ず確認**する。

## v1 で絶対に実装しないこと

- EC連携 / WebView / アプリ内ブラウザ / 外部販売サイトリンク
- Amazon・楽天・Yahoo!・ZOZO等の商品リンク
- 購入アフィリエイト / 買取アフィリエイト
- フリマ投稿 / フリマ出品文生成 / 販売用カード生成
- アプリ内SNS / ユーザー同士の売買 / スタイリスト相談
- 顔写真診断 / パーソナルカラー診断 / バーチャル試着 / 高品質AI画像生成

これらは `lib/config/feature_flags.dart` で `false` 固定。**誤って有効化しない**。

## 実装前チェック

1. 追加機能が禁止リストに該当しないか
2. 外部URLを開く導線（`url_launcher`・WebView・`http(s)://` のタップ遷移）を含まないか
3. 画像を「服・小物の記録」以外（顔・人物診断）に使っていないか
4. 「購入予定先」等は自由記述メモのみで、リンク欄を作っていないか

## 実装後チェック（grep 推奨）

```text
WebView / webview / InAppBrowser / url_launcher / launchUrl
amazon / rakuten / zozo / yahoo / affiliate
フリマ / 出品 / 販売 / メルカリ
顔診断 / パーソナルカラー / 試着
```

ヒットしたら意図を確認し、禁止事項なら削除する。

## 技術ルール（CLAUDE.md 抜粋）

1. AI APIキーを Flutter に置かない（呼び出しは Edge Functions 側）
2. 全ユーザー系テーブルで RLS を有効化し `auth.uid() = user_id` で分離
3. WebView / EC連携を実装しない
4. AIコーデは登録済みアイテムのみ。出力JSONを検証し登録外 item_id を除外
5. 体型・容姿を否定する表現（似合わない/太って見える等）を禁止

## AI出力の禁止表現チェック

AIプロンプト・出力文言を変更したら、以下が混入しないか確認する。

- 「似合わない」「太って見える」「老けて見える」など否定表現
- 「買いましょう」など過度な購入誘導
- ECサイト名・商品リンク・フリマ出品の示唆
