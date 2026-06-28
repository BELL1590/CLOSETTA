# CLOSETTA Phase 4 タスク

## 目的

v1 MVP の主要体験（登録→AIコーデ→保存→着用記録→コスパ→診断→
購入予定/買い物前チェック→共有→Free制限/Paywall/Reward）を一通りつなぎ込む。
RevenueCat / AdMob / 実AI / 天気API はモックのまま、切替構成を維持。

## 実装タスク

- [x] AIOutputValidator 強化（必須項目網羅・禁止ワード/URL断片拡張・登録外除外）
- [x] CostAnalysisService（総額/カテゴリ・ブランド別/コスパ良悪/高額未着用）
- [x] ClosetDiagnosisService（simple_closet / color_balance）
- [x] AI提案保存（outfits / outfit_items）+ 保存後の着用記録/共有導線
- [x] AI提案・コーデから WearLog への引き継ぎ（outfit_id / item_ids / 日付）
- [x] 着用回数・最終着用日・1回あたりコスト表示（Closet/ItemDetail/診断）
- [x] DiagnosisResultScreen（簡易 / コスパ / 色バランス）
- [x] 金額分析・色バランス分析 UI（パーソナルカラーにはしない）
- [x] PurchaseMemo 完成（タブ/作成/編集/削除/ステータス/買い物前チェック）
- [x] 買い物前チェック結果表示（ai-shopping-check）
- [x] 購入済みメモ → クローゼット登録（prefill）
- [x] ShareCard プレビュー + ShareCardRenderService（screenshot→PNG→OS共有）
- [x] share_cards 保存
- [x] Free制限の各画面組み込み + Paywall/Limit ダイアログ
- [x] Reward 広告モック（RewardUnlockService：reward_credits/ad_events/feature_usage_logs）
- [x] Home 次アクションカード（§6.2）
- [x] 共通エラー/空状態/ローディング（app_error_view / app_retry_view /
      app_confirm_dialog / app_limit_dialog）
- [x] Analytics イベント整理
- [x] Unit Test 3件（cost_per_wear / ai_output_validator / billing_limit_service）
- [x] docs / README 更新

## 完了条件（§25 抜粋）

- 新規登録〜オンボーディング〜Home〜登録〜AIコーデ〜保存〜着用記録〜
  コスパ〜診断〜購入予定/買い物前チェック〜共有〜Paywall〜Reward が動く構成
- AI出力Validator が動く
- 着用回数・最終着用日・1回あたりコストが表示される
- 簡易診断・金額分析・色バランス分析が表示できる
- 購入済みメモからクローゼット登録できる
- 共有カードプレビュー + share_cards 保存 + OS共有ボタン
- Free制限で Paywall、Reward広告モックで一時解放
- 主要イベントログ保存、Unit Test 最低3ファイル
- EC / WebView / フリマ / 顔写真診断 / パーソナルカラー診断が無い

## Phase 5 に残すもの

- ローカル/実機での起動・動作確認、Supabase local/remote 確認
- AI/Weather/Billing/Ads Provider を mock→本番へ切替
- 共有カード画像生成の作り込み・画像圧縮/EXIF除去の本実装
- RevenueCat / AdMob 本番接続準備
- 利用規約・プライバシーの外部ブラウザ起動（WebViewは使わない）
- UI 調整・バグ修正・テスト拡充
