import '../../../data/models/subscription_state.dart';

/// Paywall に表示する購入プラン（ストア取得のローカライズ済み情報・Phase PROD-2）。
/// 価格はハードコードせず、必ずストア（RevenueCat Offering / Package）由来にする。
class RcPlan {
  /// 'monthly' | 'annual'（PackageType から判定）。
  final String id;
  final String title;

  /// ローカライズ済み価格文字列（例: "¥480"）。ストア取得値をそのまま表示。
  final String priceString;

  /// 期間の短い説明（"毎月更新" / "1年ごとに更新" など）。
  final String periodLabel;

  const RcPlan({
    required this.id,
    required this.title,
    required this.priceString,
    required this.periodLabel,
  });

  bool get isMonthly => id == 'monthly';
  bool get isAnnual => id == 'annual';
}

/// RevenueCat 連携の抽象化（UI から SDK を直接叩かない・テスト可能にする）。
///
/// 実装:
///  - [RcRevenueCatService]（本番・purchases_flutter を使用）
///  - [NoopRevenueCatService]（mock / 未対応プラットフォーム / キー未設定）
///  - テスト用 Fake（test/support）
abstract class RevenueCatService {
  /// SDK 初期化 + Supabase user.id を App User ID として関連付け。
  /// キー未設定 / 未対応プラットフォームでは何もしない（クラッシュしない）。
  Future<void> configure({required String appUserId});

  /// 課金が実際に利用可能か（キー設定済み・対応プラットフォーム）。
  bool get isAvailable;

  /// アカウント切替（別 Supabase ユーザーでログイン）。
  Future<void> logIn(String appUserId);

  /// ログアウト（RevenueCat のユーザー関連付け解除）。二重呼び出しでも安全。
  Future<void> logOut();

  /// current Offering の月額・年額プラン（取得不可なら空）。
  Future<List<RcPlan>> getPlans();

  /// 選択プランを購入する。
  Future<PurchaseResult> purchase(RcPlan plan);

  /// 購入を復元する（ユーザー操作時のみ呼ぶ）。
  Future<PurchaseResult> restore();

  /// 現在の購読状態（CustomerInfo 由来）。取得不可なら free。
  Future<SubscriptionState> currentState();

  /// CustomerInfo 更新の監視（1回だけ登録する）。
  void listen(void Function(SubscriptionState) onChanged);

  /// 破棄（listener 解除）。
  void dispose();
}

/// mock / 未対応プラットフォーム / キー未設定時の安全な No-op 実装。
/// Paywall は「価格情報を取得できませんでした」＋購入CTA disabled になる。
class NoopRevenueCatService implements RevenueCatService {
  const NoopRevenueCatService();

  @override
  bool get isAvailable => false;

  @override
  Future<void> configure({required String appUserId}) async {}

  @override
  Future<void> logIn(String appUserId) async {}

  @override
  Future<void> logOut() async {}

  @override
  Future<List<RcPlan>> getPlans() async => const [];

  @override
  Future<PurchaseResult> purchase(RcPlan plan) async =>
      const PurchaseResult(PurchaseOutcome.configuration);

  @override
  Future<PurchaseResult> restore() async =>
      const PurchaseResult(PurchaseOutcome.noEntitlement);

  @override
  Future<SubscriptionState> currentState() async => SubscriptionState.free;

  @override
  void listen(void Function(SubscriptionState) onChanged) {}

  @override
  void dispose() {}
}
