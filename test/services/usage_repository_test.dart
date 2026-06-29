import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/models/usage_limits.dart';
import 'package:closetta/data/repositories/usage_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.17：UsageRepository（mockモード）。
void main() {
  tearDown(() {
    MockData.instance.user =
        MockData.instance.user.copyWith(plan: 'free');
  });

  test('itemCount は mock のアイテム数と一致し、thumbnail null でも落ちない', () async {
    final s = await UsageRepository().fetchUsageSummary();
    expect(s.itemCount, MockData.instance.items.length);
    // mock 画像はバイト未設定でも 0 で集計（例外なし）
    expect(s.storageBytes, greaterThanOrEqualTo(0));
  });

  test('Free は 50件 / 300MB の上限', () async {
    MockData.instance.user =
        MockData.instance.user.copyWith(plan: 'free');
    final s = await UsageRepository().fetchUsageSummary();
    expect(s.maxItems, UsageLimits.freeMaxItems);
    expect(s.maxStorageBytes, UsageLimits.freeMaxStorageBytes);
    expect(s.isPremium, isFalse);
  });

  test('Premium は 1000件 / 5GB の上限', () async {
    MockData.instance.user =
        MockData.instance.user.copyWith(plan: 'premium');
    final s = await UsageRepository().fetchUsageSummary();
    expect(s.maxItems, UsageLimits.premiumMaxItems);
    expect(s.maxStorageBytes, UsageLimits.premiumMaxStorageBytes);
    expect(s.isPremium, isTrue);
  });
}
