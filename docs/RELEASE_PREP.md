# CLOSETTA リリース準備（Phase 5 → 6 向け）

本番公開はまだ行わない。公開前に必要な作業の棚卸し。

## App Store（iOS）
- [ ] Apple Developer Program 登録
- [ ] Bundle ID / 証明書 / プロビジョニング
- [ ] App Store Connect アプリ作成
- [ ] スクリーンショット（各端末サイズ）
- [ ] アプリ説明・キーワード・カテゴリ（クローゼット管理・AIコーデ提案）
- [ ] プライバシー「ニュートリションラベル」（写真・位置情報の扱い）
- [ ] ATT（必要なら）/ 広告SDK申告

## Google Play（Android）
- [ ] Google Play Console 登録
- [ ] 署名鍵（Play App Signing）
- [ ] データセーフティフォーム
- [ ] スクリーンショット・フィーチャーグラフィック
- [ ] 内部/クローズドテストトラック

## 規約・ポリシー
- [ ] 利用規約（アプリ内 placeholder → 本文）
- [ ] プライバシーポリシー（市区町村レベルの位置情報のみ・顔写真診断なしを明記）
- [ ] 外部リンクは **OS 共有 / 外部ブラウザ起動**（WebView 不使用）

## 課金（RevenueCat）
- [ ] App Store / Google Play の商品（月額・年額・AIクレジットパック）
- [ ] RevenueCat Entitlement 設定
- [ ] サブスクと消耗型 AIクレジットの分離管理
- [ ] 復元・レシート検証・Webhook

## 広告（AdMob）
- [ ] AdMob アプリ・広告ユニット（バナー / リワード）
- [ ] Premium 非表示の確認
- [ ] 子供向け扱い / 同意（UMP）

## AI API 予算
- [ ] OpenAI / Gemini キーは **Edge Functions の secrets** のみ
- [ ] `feature_usage_logs` でコスト集計、上限アラート
- [ ] 出力検証（登録外item除外・禁止表現）を本番でも必須化

## 天気 API
- [ ] Open-Meteo（無料・キー不要）or WeatherAPI.com を選定
- [ ] `weather_forecasts` キャッシュ TTL の調整

## セキュリティ最終確認
- [ ] Flutter にサーバー秘密鍵が無い
- [ ] RLS 全テーブル有効・本人分離
- [ ] Storage パスは {user_id} 配下のみ
- [ ] 画像の EXIF 位置情報削除を本実装（image_utils TODO 解消）
