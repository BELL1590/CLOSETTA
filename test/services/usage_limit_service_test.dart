import 'package:closetta/data/models/usage_limits.dart';
import 'package:closetta/data/models/usage_summary.dart';
import 'package:closetta/domain/services/usage_limit_service.dart';
import 'package:flutter_test/flutter_test.dart';

UsageSummary summary({
  int itemCount = 0,
  int imageCount = 0,
  int storageBytes = 0,
  bool premium = false,
}) {
  final limits = premium ? UsageLimits.premium : UsageLimits.free;
  return UsageSummary(
    itemCount: itemCount,
    imageCount: imageCount,
    storageBytes: storageBytes,
    maxItems: limits.maxItems,
    maxStorageBytes: limits.maxStorageBytes,
    isPremium: premium,
    plan: premium ? 'premium' : 'free',
  );
}

void main() {
  final svc = UsageLimitService();

  group('limitsFor', () {
    test('Free は 30件 / 300MB', () {
      final l = svc.limitsFor(isPremium: false, plan: 'free');
      expect(l.maxItems, 30);
      expect(l.maxStorageBytes, 300 * 1024 * 1024);
    });
    test('Premium は 1000件 / 5GB', () {
      final l = svc.limitsFor(isPremium: true, plan: 'free');
      expect(l.maxItems, 1000);
      expect(l.maxStorageBytes, 5 * 1024 * 1024 * 1024);
    });
    test('plan == premium でも Premium 扱い', () {
      final l = svc.limitsFor(isPremium: false, plan: 'premium');
      expect(l.maxItems, 1000);
    });
  });

  group('canAddItem（Free 30）', () {
    test('29件は登録できる', () {
      expect(svc.canAddItem(summary(itemCount: 29)), isTrue);
    });
    test('30件は登録できない', () {
      expect(svc.canAddItem(summary(itemCount: 30)), isFalse);
      expect(svc.blockedReasonForNewItem(summary(itemCount: 30)), isNotNull);
    });
    test('Premium は 999件で登録可', () {
      expect(svc.canAddItem(summary(itemCount: 999, premium: true)), isTrue);
    });
  });

  group('画像容量では登録を止めない（容量制限は廃止）', () {
    test('容量が上限を超えていても itemCount が範囲内なら登録できる', () {
      final s = summary(itemCount: 5, storageBytes: 999 * 1024 * 1024);
      expect(svc.canAddItem(s), isTrue);
      expect(svc.blockedReasonForNewItem(s), isNull);
    });
  });

  group('near / critical / reached', () {
    test('80%以上で near', () {
      expect(summary(itemCount: 24).isNearItemLimit, isTrue); // 24/30=0.8
      expect(summary(itemCount: 23).isNearItemLimit, isFalse);
    });
    test('95%以上で critical', () {
      expect(summary(itemCount: 29).isCriticalItemLimit, isTrue); // 29/30=0.966
      expect(summary(itemCount: 28).isCriticalItemLimit, isFalse); // 0.933
    });
    test('100%以上で limit reached', () {
      expect(summary(itemCount: 30).isItemLimitReached, isTrue);
      final s = summary(storageBytes: 300 * 1024 * 1024);
      expect(s.isStorageLimitReached, isTrue);
    });
  });

  group('statusMessage', () {
    test('100%で制限文', () {
      expect(svc.statusMessage(summary(itemCount: 30)), contains('上限に達'));
    });
    test('余裕ありメッセージ', () {
      expect(svc.statusMessage(summary(itemCount: 1)), 'まだ登録できます');
    });
  });
}
