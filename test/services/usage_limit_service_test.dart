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

  group('canAddImage（容量・追加分考慮）', () {
    test('追加で上限を超えなければ可', () {
      final s = summary(storageBytes: 100 * 1024 * 1024); // 100MB
      expect(
          svc.canAddImage(summary: s, estimatedAdditionalBytes: 50 * 1024 * 1024),
          isTrue);
    });
    test('追加で上限を超えるなら不可', () {
      final s = summary(storageBytes: 290 * 1024 * 1024); // 290MB
      expect(
          svc.canAddImage(summary: s, estimatedAdditionalBytes: 20 * 1024 * 1024),
          isFalse);
      expect(
        svc.blockedReasonForImageUpload(
            summary: s, estimatedAdditionalBytes: 20 * 1024 * 1024),
        isNotNull,
      );
    });
    test('編集の差し替えは追加分を旧画像分差し引いた値で渡せる（負なら必ず可）', () {
      final s = summary(storageBytes: 295 * 1024 * 1024);
      // 旧5MB→新3MB（additional = -2MB）
      expect(
          svc.canAddImage(summary: s, estimatedAdditionalBytes: -2 * 1024 * 1024),
          isTrue);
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
      expect(svc.statusMessage(summary(itemCount: 1)), 'まだ余裕があります');
    });
  });
}
