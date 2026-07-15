import 'package:closetta/app.dart';
import 'package:closetta/core/providers.dart';
import 'package:closetta/core/router/app_router.dart';
import 'package:closetta/core/router/route_names.dart';
import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_auth_repository.dart';

/// Phase UI-8：v1到達可能な主要ルートの一括スモーク。
/// 実ルーターで各画面を開き、320px幅 × textScale 1.3 で
/// 例外（RenderFlex overflow 含む）が出ないことをスキン別に確認する。
void main() {
  tearDown(() {
    MockData.instance.user =
        MockData.instance.user.copyWith(designTheme: 'standard');
  });

  // (ルート, extra) — 一般ユーザーが v1 で到達可能な主要画面。
  final routes = <(String, Object?)>[
    (RouteNames.home, null),
    (RouteNames.closet, null),
    (RouteNames.outfits, null),
    (RouteNames.settings, null),
    (RouteNames.itemForm, null),
    (RouteNames.itemDetail, 'm1'),
    (RouteNames.wearLog, null),
    (RouteNames.purchaseMemo, null),
    (RouteNames.purchaseMemoForm, null),
    (RouteNames.paywall, 'テスト起点'),
  ];

  Future<ProviderContainer> boot(WidgetTester tester) async {
    tester.view.physicalSize = const Size(320, 2600);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final container = ProviderContainer(overrides: [
      authRepositoryProvider
          .overrideWithValue(FakeAuthRepository(loggedIn: true)),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container, child: const ClosettaApp()));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    return container;
  }

  for (final skin in ['standard', 'closettaRose']) {
    group('320px × textScale1.3（$skin）', () {
      for (final (route, extra) in routes) {
        testWidgets('$route が overflow / 例外なしで表示できる', (tester) async {
          MockData.instance.user =
              MockData.instance.user.copyWith(designTheme: skin);
          final container = await boot(tester);
          container.read(routerProvider).push(route, extra: extra);
          await tester.pumpAndSettle(const Duration(milliseconds: 300));
          expect(tester.takeException(), isNull, reason: '$skin $route');
        });
      }
    });
  }

  group('compact / soft 互換（保存済み値でクラッシュしない）', () {
    for (final legacy in ['compact', 'soft']) {
      testWidgets('designTheme=$legacy でも Home が表示できる', (tester) async {
        MockData.instance.user =
            MockData.instance.user.copyWith(designTheme: legacy);
        await boot(tester);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('未知の designTheme は standard として表示できる', (tester) async {
      MockData.instance.user =
          MockData.instance.user.copyWith(designTheme: 'unknown-skin');
      await boot(tester);
      expect(tester.takeException(), isNull);
    });
  });
}
