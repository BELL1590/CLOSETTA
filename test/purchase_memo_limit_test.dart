import 'package:closetta/data/models/usage_limits.dart';
import 'package:closetta/data/models/usage_summary.dart';
import 'package:closetta/domain/services/usage_limit_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.21：購入予定メモの件数制限（Free 20 / Premium 200）。
UsageSummary _summary({required int memoCount, bool premium = false}) {
  final l = premium ? UsageLimits.premium : UsageLimits.free;
  return UsageSummary(
    itemCount: 0,
    imageCount: 0,
    storageBytes: 0,
    maxItems: l.maxItems,
    maxStorageBytes: l.maxStorageBytes,
    isPremium: premium,
    plan: premium ? 'premium' : 'free',
    purchaseMemoCount: memoCount,
    maxPurchaseMemos: l.maxPurchaseMemos,
  );
}

void main() {
  final svc = UsageLimitService();

  test('上限値は Free 20 / Premium 200', () {
    expect(UsageLimits.freeMaxPurchaseMemos, 20);
    expect(UsageLimits.premiumMaxPurchaseMemos, 200);
    expect(UsageLimits.free.maxPurchaseMemos, 20);
    expect(UsageLimits.premium.maxPurchaseMemos, 200);
  });

  group('Free（20件）', () {
    test('19件なら追加可能', () {
      final s = _summary(memoCount: 19);
      expect(svc.canAddPurchaseMemo(s), isTrue);
      expect(svc.blockedReasonForNewMemo(s), isNull);
    });
    test('20件なら追加不可（メッセージに20）', () {
      final s = _summary(memoCount: 20);
      expect(svc.canAddPurchaseMemo(s), isFalse);
      expect(s.isMemoLimitReached, isTrue);
      expect(svc.blockedReasonForNewMemo(s), contains('20'));
    });
  });

  group('Premium（200件）', () {
    test('199件なら追加可能', () {
      expect(
          svc.canAddPurchaseMemo(_summary(memoCount: 199, premium: true)),
          isTrue);
    });
    test('200件なら追加不可（メッセージに200）', () {
      final s = _summary(memoCount: 200, premium: true);
      expect(svc.canAddPurchaseMemo(s), isFalse);
      expect(svc.blockedReasonForNewMemo(s), contains('200'));
    });
  });

  test('ラベルは n / max 件', () {
    expect(svc.purchaseMemoLabel(_summary(memoCount: 3)), '3 / 20 件');
  });
}
