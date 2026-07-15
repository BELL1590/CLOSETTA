/// 機能フラグ
///
/// v1で「実装しない」機能は false 固定とし、誤って有効化されないようにする。
/// （CLAUDE.md / 仕様書の禁止事項に対応）
class FeatureFlags {
  // --- v1 で有効 ---
  static const bool aiOutfit = true;
  static const bool weatherCard = true;
  // 診断3種・金額分析は v1 では一般ユーザー向けに一時非表示（UI-7D 補正3）。
  // 入口・ルート・BottomNav を閉じる。内部 Service / Model / DB は温存し、
  // 将来この既定値を true に戻すだけで再表示できる状態を保つ。
  static const bool diagnosis = false;
  static const bool shoppingCheck = true;
  static const bool shareCard = true;
  static const bool ads = true;
  static const bool paywall = true;

  // --- v1 で実装しない（禁止事項）---
  static const bool ecIntegration = false; // EC連携
  static const bool webView = false; // WebView / アプリ内ブラウザ
  static const bool externalShopLink = false; // 外部販売サイトリンク
  static const bool affiliate = false; // 購入/買取アフィリエイト
  static const bool fleaMarketPost = false; // フリマ投稿・出品文
  static const bool sellingCard = false; // 販売用カード生成
  static const bool inAppSns = false; // アプリ内SNS
  static const bool stylistConsult = false; // スタイリスト相談
  static const bool faceDiagnosis = false; // 顔写真診断
  static const bool personalColor = false; // パーソナルカラー診断
  static const bool virtualTryOn = false; // バーチャル試着
  static const bool highQualityAiImage = false; // 高品質AI画像生成

  // --- 後続フェーズで接続 ---
  static const bool aiAutoTagging = false; // 画像からのAIタグ付け（配置のみ）
  static const bool realRevenueCat = false; // 課金は v1 ではスタブ
  static const bool realAdMob = false; // 広告は v1 ではモック
}
