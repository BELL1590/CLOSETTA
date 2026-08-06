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

  // よくある質問（Phase OPS-2）。詳細は extra で FaqArticle を渡す
  // （任意 slug を URL から解決させない＝外部からの深い遷移を作らない）。
  static const String faq = '/faq';
  static const String faqDetail = '/faq/detail';

  /// サービス状況（Phase OPS-4）。未ログインでも開ける。
  static const String serviceStatus = '/service-status';

  /// 必須更新の案内（Phase OPS-7）。更新するまでコア機能へ入れない。
  /// この画面からも FAQ / 問い合わせ / 法務 / サービス状況は開ける。
  static const String requiredUpdate = '/required-update';

  /// 新機能・更新履歴（Phase OPS-7）。公開 Release Notes だけを表示する。
  static const String whatsNew = '/whats-new';

  // アプリ内問い合わせ（Phase OPS-3）。
  // 詳細は extra で publicId（文字列）を渡す。Guest Token は URL に載せない。
  static const String supportTickets = '/support/tickets';
  static const String supportTicketNew = '/support/tickets/new';
  static const String supportTicketDetail = '/support/ticket-detail';

  // 法務・問い合わせ（Phase PROD-5）
  static const String legal = '/legal'; // extra: LegalDoc
  static const String contact = '/contact';
  static const String consent = '/consent';
}
