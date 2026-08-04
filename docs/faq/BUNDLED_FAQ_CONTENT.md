# 同梱 FAQ の内容（OPS-2）

作成: Phase OPS-2
実体: `assets/faq/faq_snapshot_ja.json`（`pubspec.yaml` の assets に登録済み）

> **Supabase 本番適用・Edge Function デプロイ・Cron 設定は未実施。**
> 現時点でアプリに表示されるのは、この同梱 FAQ だけです。

同梱 FAQ は、初回起動・オフライン・Remote 取得の失敗時に使う **最後の砦**です。
Ops から書き換えることはできません（更新にはアプリのリリースが必要）。

## 方針

- 内容は現在の実装・プラン仕様・法務導線に一致させる
- **未実装の機能を案内しない**
- **返金の可否を断定しない**（App Store / Google Play が判断する旨を案内）
- 解約は**ストアの正式な導線**へ案内する
- 外部URL・画像・HTML を入れない（アプリ側の検証で弾かれる）
- 個別のユーザー情報・サポート担当者名を書かない

## 収録記事

| # | カテゴリ | タイトル | slug | 概要 |
| --- | --- | --- | --- | --- |
| 1 | はじめに | CLOSETTAでできること | `what-you-can-do` | 手持ちの服の管理、天気に合わせたAIコーデ提案、着用記録、購入予定メモが使えます。 |
| 2 | アカウント | 認証コードが届きません | `otp-not-received` | 迷惑メールフォルダと入力したメールアドレスをご確認ください。 |
| 3 | アカウント | Googleでログインできません | `google-signin-failed` | 端末のGoogleアカウント設定と通信環境をご確認ください。 |
| 4 | アイテム登録 | 写真を選べません | `cannot-select-photo` | 写真へのアクセス許可をご確認ください。 |
| 5 | アイテム登録 | カメラを利用できません | `cannot-use-camera` | カメラへのアクセス許可をご確認ください。 |
| 6 | アイテム登録 | アイテムを登録する方法 | `how-to-register-item` | クローゼットタブの追加ボタンから、写真・カテゴリ・金額などを登録できます。 |
| 7 | AI機能 | AI画像入力補助について | `ai-image-tagging` | 写真からカテゴリや色の候補を提案し、入力の手間を減らす機能です。 |
| 8 | AI機能 | AIコーデを作成する方法 | `how-to-create-outfit` | 提案タブから、天気を参考にしたコーデをAIが作成します。 |
| 9 | AI機能 | AIの利用回数と上限について | `ai-usage-limit` | プランごとに1日の利用回数の上限があります。 |
| 10 | 通知 | 通知が届きません | `push-not-received` | 端末の通知許可とアプリ内の通知設定をご確認ください。 |
| 11 | 通知 | 運営からのお知らせを止めたい | `stop-announcements` | 設定 → 通知 から、お知らせの受信だけをオフにできます。 |
| 12 | Premium・課金 | Premiumでできること | `premium-benefits` | AI機能の利用回数が増え、広告表示が変わります。 |
| 13 | Premium・課金 | 購入を復元したい | `restore-purchase` | Premium紹介画面の「購入を復元」からお試しください。 |
| 14 | Premium・課金 | Premiumを解約したい | `cancel-premium` | 解約はApp Store / Google Playの定期購入設定から行います。 |
| 15 | Premium・課金 | 返金について | `about-refund` | 返金の可否はApp Store / Google Playの規約に基づき、各ストアが判断します。 |
| 16 | プライバシー・退会 | アカウントを削除したい | `delete-account` | 設定の一番下から削除できます。削除すると元に戻せません。 |
| 17 | プライバシー・退会 | 画像とAIデータの取り扱い | `data-handling` | 画像は服・小物の記録用途のみに使い、位置情報は保存しません。 |
| 18 | 不具合・トラブル | 不具合を報告したい | `report-a-problem` | お問い合わせからご連絡ください。状況を書いていただけると助かります。 |

合計 **18 記事** / **8 カテゴリ**。

## カテゴリ

| キー | 表示名 |
| --- | --- |
| `getting_started` | はじめに |
| `account` | アカウント |
| `item_registration` | アイテム登録 |
| `ai_features` | AI機能 |
| `notifications` | 通知 |
| `premium_billing` | Premium・課金 |
| `troubleshooting` | 不具合・トラブル |
| `privacy_deletion` | プライバシー・退会 |

`snapshotVersion` は `0`（同梱であることを示す）。Remote から新しい Snapshot を
取得すると、そちらが優先されます。

## 検証

同梱 Snapshot もアプリ側で `FaqSnapshot.tryParse()` の検証を通ります。
1 件でも不正（HTML・画像・外部リンク・本文長超過・未知の platform / plan・
不正な Version 条件・ID / slug 重複・未知の categoryKey）があると
**同梱 FAQ 全体が採用されません**。編集時は必ず検証を通してください。

## 更新手順

1. `assets/faq/faq_snapshot_ja.json` を編集する
2. この一覧（`docs/faq/BUNDLED_FAQ_CONTENT.md`）も更新する
3. `flutter analyze` と FAQ のテストを通す
4. アプリのリリースに含める
