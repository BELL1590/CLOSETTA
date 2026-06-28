import 'package:closetta/core/constants/plan_constants.dart';
import 'package:closetta/data/models/user_profile.dart';
import 'package:closetta/domain/services/billing_limit_service.dart';
import 'package:flutter_test/flutter_test.dart';

const _free = UserProfile(id: 'u', plan: 'free');
const _premium = UserProfile(id: 'u', plan: 'premium');

void main() {
  final svc = BillingLimitService();

  group('クローゼット登録上限', () {
    test('Free 30点未満は未到達', () {
      expect(svc.isWardrobeLimitReached(_free, 29), isFalse);
    });
    test('Free 30点到達で制限', () {
      expect(svc.isWardrobeLimitReached(_free, 30), isTrue);
    });
    test('Premium は無制限', () {
      expect(svc.isWardrobeLimitReached(_premium, 1000), isFalse);
    });
  });

  group('購入予定メモ月次上限', () {
    test('Free 5件到達で制限', () {
      expect(
        svc.isPurchaseMemoLimitReached(_free, PlanLimits.freePurchaseMemoPerMonth),
        isTrue,
      );
    });
    test('Premium は無制限', () {
      expect(svc.isPurchaseMemoLimitReached(_premium, 100), isFalse);
    });
  });

  group('AIコーデ日次上限', () {
    test('Free は 1', () {
      expect(svc.aiOutfitDailyLimit(_free), PlanLimits.freeAiOutfitPerDay);
    });
    test('Premium は 10', () {
      expect(svc.aiOutfitDailyLimit(_premium), PlanLimits.premiumAiOutfitPerDay);
    });
  });
}
