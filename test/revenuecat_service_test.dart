import 'package:closetta/data/models/subscription_state.dart';
import 'package:closetta/domain/services/revenuecat/revenuecat_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// PROD-2：RevenueCat サービス抽象化と Noop の安全性。
void main() {
  group('NoopRevenueCatService（mock/未対応/キー未設定）', () {
    const svc = NoopRevenueCatService();

    test('isAvailable=false・購入不可・復元は購入なし', () async {
      expect(svc.isAvailable, isFalse);
      expect(await svc.getPlans(), isEmpty);
      final purchase = await svc.purchase(const RcPlan(
          id: 'monthly', title: '月額', priceString: '', periodLabel: ''));
      expect(purchase.outcome, PurchaseOutcome.configuration);
      final restore = await svc.restore();
      expect(restore.outcome, PurchaseOutcome.noEntitlement);
    });

    test('configure / logIn / logOut / listen はクラッシュしない', () async {
      await svc.configure(appUserId: 'u');
      await svc.logIn('u2');
      await svc.logOut();
      svc.listen((_) {});
      svc.dispose();
      expect(await svc.currentState(), SubscriptionState.free);
    });
  });

  group('SubscriptionState', () {
    test('free は Premium 非アクティブ・管理URLなし', () {
      expect(SubscriptionState.free.isActivePremium, isFalse);
      expect(SubscriptionState.free.hasManagementUrl, isFalse);
    });

    test('managementUrl があれば hasManagementUrl=true', () {
      const s = SubscriptionState(
          isActivePremium: true, managementUrl: 'https://apps.apple.com/x');
      expect(s.hasManagementUrl, isTrue);
    });
  });
}
