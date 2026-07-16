import 'dart:async';

import 'package:closetta/core/providers.dart';
import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/models/user_profile.dart';
import 'package:closetta/domain/services/ads/ads_service.dart';
import 'package:closetta/features/ads/widgets/ad_banner_slot.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// PROD-3：広告の中央ゲート（plan 不明/Premium は広告なし）と Noop の安全性。
void main() {
  tearDown(() {
    MockData.instance.user =
        MockData.instance.user.copyWith(plan: 'free');
  });

  group('adsAllowedProvider（中央ゲート）', () {
    test('Free（取得済み）は true', () async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      await c.read(currentProfileProvider.future);
      expect(c.read(adsAllowedProvider), isTrue);
    });

    test('Premium は false', () async {
      MockData.instance.user =
          MockData.instance.user.copyWith(plan: 'premium');
      final c = ProviderContainer();
      addTearDown(c.dispose);
      await c.read(currentProfileProvider.future);
      expect(c.read(adsAllowedProvider), isFalse);
    });

    test('plan loading / unknown は false（広告なし）', () {
      final never = Completer<UserProfile?>();
      final c = ProviderContainer(overrides: [
        currentProfileProvider.overrideWith((ref) => never.future),
      ]);
      addTearDown(c.dispose);
      expect(c.read(adsAllowedProvider), isFalse);
    });
  });

  group('NoopAdsService（mock/未対応/ID未設定）', () {
    const svc = NoopAdsService();

    test('広告不可・バナー null・リワード unavailable', () async {
      expect(svc.isAvailable, isFalse);
      expect(await svc.createBanner(width: 320), isNull);
      expect(await svc.showRewarded(sessionId: 's'),
          RewardedAdOutcome.unavailable);
      expect(await svc.isPrivacyOptionsRequired(), isFalse);
    });

    test('initialize / ATT / privacy / dispose はクラッシュしない', () async {
      await svc.initialize();
      await svc.requestAttIfNeeded();
      await svc.showPrivacyOptionsForm();
      await svc.disposeAllAds();
    });
  });

  group('AdBannerSlot', () {
    Future<void> pump(WidgetTester tester,
        {List<Override> overrides = const []}) async {
      await tester.pumpWidget(ProviderScope(
        overrides: overrides,
        child: const MaterialApp(
          home: Scaffold(body: AdBannerSlot()),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('Free（mock）はプレースホルダー表示', (tester) async {
      await pump(tester);
      await tester.pumpAndSettle();
      expect(find.text('広告スペース'), findsOneWidget);
    });

    testWidgets('Premium は何も出さない（プレースホルダーもなし）', (tester) async {
      MockData.instance.user =
          MockData.instance.user.copyWith(plan: 'premium');
      await pump(tester);
      await tester.pumpAndSettle();
      expect(find.text('広告スペース'), findsNothing);
    });

    testWidgets('plan loading 中は何も出さない', (tester) async {
      final never = Completer<UserProfile?>();
      await pump(tester, overrides: [
        currentProfileProvider.overrideWith((ref) => never.future),
      ]);
      expect(find.text('広告スペース'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
