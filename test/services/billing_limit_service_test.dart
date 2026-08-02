import 'package:closetta/core/constants/plan_constants.dart';
import 'package:closetta/data/models/user_profile.dart';
import 'package:closetta/domain/services/billing_limit_service.dart';
import 'package:flutter_test/flutter_test.dart';

const _free = UserProfile(id: 'u', plan: 'free');
const _premium = UserProfile(id: 'u', plan: 'premium');

void main() {
  final svc = BillingLimitService();

  // クローゼット・購入予定メモの件数上限は UsageLimitService に一本化済み（Phase 5.28）。
  // → test/services/usage_limit_service_test.dart / test/purchase_memo_limit_test.dart で検証。

  group('AIコーデ日次上限', () {
    test('Free は 1', () {
      expect(svc.aiOutfitDailyLimit(_free), PlanLimits.freeAiOutfitPerDay);
    });
    test('Premium は 10', () {
      expect(
          svc.aiOutfitDailyLimit(_premium), PlanLimits.premiumAiOutfitPerDay);
    });
  });
}
