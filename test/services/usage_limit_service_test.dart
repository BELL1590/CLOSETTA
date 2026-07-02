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

  group('limitsFor（Phase 5.28：plan を正として一本化）', () {
    test('plan=free は 30件 / メモ20件', () {
      final l = svc.limitsFor(plan: 'free');
      expect(l.maxItems, 30);
      expect(l.maxPurchaseMemos, 20);
    });
    test('plan=premium は 1000件 / メモ200件', () {
      final l = svc.limitsFor(plan: 'premium');
      expect(l.maxItems, 1000);
      expect(l.maxPurchaseMemos, 200);
    });
    test('plan=null / 未知値は Free 扱い', () {
      expect(svc.limitsFor(plan: null).maxItems, 30);
      expect(svc.limitsFor(plan: 'unknown').maxItems, 30);
    });
    test('is_premium 相当のフラグでは判定しない（plan=free なら Free）', () {
      // Phase 5.28：limitsFor は plan のみを見る（is_premium 引数は廃止）
      expect(svc.limitsFor(plan: 'free').maxItems, 30);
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
