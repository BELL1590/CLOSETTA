/// プラン・Free制限関連の定数
enum AppPlan { free, premium }

extension AppPlanX on AppPlan {
  String get value => name; // 'free' | 'premium'
  bool get isPremium => this == AppPlan.premium;

  static AppPlan fromString(String? v) =>
      v == 'premium' ? AppPlan.premium : AppPlan.free;
}

/// 共有カードの種類
class ShareCardTypes {
  static const Map<String, String> labels = {
    'outfit': 'コーデ共有カード',
    'weather_outfit': '天気コーデカード',
    'diagnosis': 'クローゼット診断カード',
    'overspend': '買いすぎ防止カード',
    'cost': 'コスパ分析カード',
  };
}

/// 購入予定メモのステータス
class PurchaseMemoStatus {
  static const Map<String, String> labels = {
    'considering': '検討中',
    'hold': '保留',
    'planned': '買う予定',
    'purchased': '購入済み',
    'skipped': '見送り',
  };

  /// 1行固定セグメント用の短縮ラベル（内部値は変えない・Phase 5.21）。
  static const Map<String, String> shortLabels = {
    'considering': '検討',
    'hold': '保留',
    'planned': '買う',
    'purchased': '済',
    'skipped': '見送り',
  };

  static List<String> get keys => labels.keys.toList();
}

/// Free / Premium の制限値（クライアント側のゲーティング用。サーバーと同値）
class PlanLimits {
  // 件数系（服・小物30/1000、購入予定メモ20/200）は UsageLimits に一本化済み（Phase 5.28）。
  // Free
  static const int freeAiOutfitPerDay = 1; // AIコーデ提案
  static const int freeRewardPerDay = 3; // リワード広告追加
  static const int freeDiagnosisPerMonth = 1; // 簡易診断
  static const int freeShoppingCheckPerMonth = 1; // 買い物前チェック
  static const int freeShareCardPerMonth = 3; // SNS共有カード
  // 購入予定メモは月次でなく総数制限（UsageLimits.freeMaxPurchaseMemos = 20）へ移行済み

  // Premium
  static const int premiumAiOutfitPerDay = 10; // AIコーデ提案
  // 登録点数・診断等は実質無制限
  static const int unlimited = 1 << 30;
}
