/// 機能フラグ
///
/// v1で「実装しない」機能は false 固定とし、誤って有効化されないようにする。
/// 仕様書 1.2 / 16 の禁止事項に対応。
class FeatureFlags {
  // --- v1 で有効 ---
  static const bool aiOutfit = true;
  static const bool weatherCard = true;
  static const bool diagnosis = true;
  static const bool shoppingCheck = true;
  static const bool shareCard = true;
  static const bool ads = true;
  static const bool paywall = true;

  // --- v1 で実装しない（禁止事項）---
  static const bool ecIntegration = false; // EC連携
  static const bool webView = false; // WebView / アプリ内ブラウザ
  static const bool externalEcLink = false; // 外部ECリンク
  static const bool fleaMarketPost = false; // フリマ投稿
  static const bool inAppSns = false; // アプリ内SNS
  static const bool faceDiagnosis = false; // 顔写真診断
  static const bool personalColor = false; // パーソナルカラー診断
  static const bool virtualTryOn = false; // バーチャル試着
  static const bool premiumPlus = false; // Premium Plus

  // --- 実装時に切替可能 ---
  static const bool aiAutoTagging = false; // 画像からのAIタグ付け（v1は任意）
  static const bool realRevenueCat = false; // 課金は v1 ではスタブ
}
