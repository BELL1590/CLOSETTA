/// ルートパス・名前の定義
class RouteNames {
  // 初期フロー
  static const String splash = '/';
  static const String auth = '/auth';
  static const String onboarding = '/onboarding';

  // ボトムナビ4タブ（ホーム / クローゼット / 提案 / 記録・UI-1 §6）
  static const String home = '/home';
  static const String closet = '/closet';
  static const String outfits = '/outfits'; // 提案タブ
  static const String records = '/records'; // 記録タブ（着用記録の一覧）
  static const String diagnosis = '/diagnosis';
  static const String diagnosisResult = '/diagnosis-result';

  /// 設定（ホーム右上の歯車から開く補助画面・下部ナビは出さない・UI-7 §2）。
  static const String settings = '/settings';

  /// 設定の子画面（すべて root navigator 配下のフルスクリーン）。
  static const String profileSettings = '/settings/profile';
  static const String notificationSettings = '/settings/notifications';
  static const String aiDataUsage = '/settings/ai-data-usage';

  // 詳細・サブ画面
  static const String itemForm = '/item-form';
  static const String itemDetail = '/item-detail';
  static const String outfitDetail = '/outfit-detail';
  static const String aiOutfit = '/ai-outfit';
  static const String wearLog = '/wear-log';
  static const String purchaseMemo = '/purchase-memo';
  static const String purchaseMemoForm = '/purchase-memo-form';
  static const String paywall = '/paywall';

  /// 課金完了画面（Phase UI-8 §13）。extra: PremiumSuccessSource
  static const String premiumSuccess = '/premium-success';

  // 法務・問い合わせ（Phase PROD-5）
  static const String legal = '/legal'; // extra: LegalDoc
  static const String contact = '/contact';
  static const String consent = '/consent';

  // 管理者専用（Phase 5.29・Settings からのみ遷移）
  static const String adminDashboard = '/settings/admin';
  static const String aiProviderAdmin = '/settings/admin/ai-provider';
  static const String adminTestPush = '/settings/admin/test-push';
}
