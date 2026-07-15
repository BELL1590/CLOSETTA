import 'package:closetta/data/models/subscription_state.dart';
import 'package:closetta/domain/services/revenuecat/revenuecat_service.dart';

/// テスト用の RevenueCat サービス Fake（native SDK を使わない・PROD-2）。
/// offerings / 購入結果 / 復元結果を差し替えて Paywall の状態遷移を検証する。
class FakeRevenueCatService implements RevenueCatService {
  bool available;
  List<RcPlan> plans;
  PurchaseOutcome purchaseOutcome;
  PurchaseOutcome restoreOutcome;
  SubscriptionState state;

  int purchaseCalls = 0;
  int restoreCalls = 0;
  int configureCalls = 0;
  int logOutCalls = 0;
  RcPlan? lastPurchased;

  FakeRevenueCatService({
    this.available = true,
    this.plans = const [],
    this.purchaseOutcome = PurchaseOutcome.success,
    this.restoreOutcome = PurchaseOutcome.success,
    this.state = const SubscriptionState(isActivePremium: true),
  });

  static const monthly = RcPlan(
      id: 'monthly', title: '月額', priceString: '¥480', periodLabel: '毎月更新');
  static const annual = RcPlan(
      id: 'annual', title: '年額', priceString: '¥3,800', periodLabel: '1年ごとに更新');

  @override
  bool get isAvailable => available;

  @override
  Future<void> configure({required String appUserId}) async {
    configureCalls++;
  }

  @override
  Future<void> logIn(String appUserId) async {}

  @override
  Future<void> logOut() async {
    logOutCalls++;
  }

  @override
  Future<List<RcPlan>> getPlans() async => plans;

  @override
  Future<PurchaseResult> purchase(RcPlan plan) async {
    purchaseCalls++;
    lastPurchased = plan;
    return PurchaseResult(purchaseOutcome,
        state: purchaseOutcome == PurchaseOutcome.success ? state : null);
  }

  @override
  Future<PurchaseResult> restore() async {
    restoreCalls++;
    return PurchaseResult(restoreOutcome,
        state: restoreOutcome == PurchaseOutcome.success ? state : null);
  }

  @override
  Future<SubscriptionState> currentState() async => state;

  @override
  void listen(void Function(SubscriptionState) onChanged) {}

  @override
  void dispose() {}
}
