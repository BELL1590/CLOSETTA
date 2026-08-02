import 'package:closetta/app.dart';
import 'package:closetta/config/feature_flags.dart';
import 'package:closetta/core/providers.dart';
import 'package:closetta/core/router/app_router.dart';
import 'package:closetta/core/router/route_names.dart';
import 'package:closetta/features/diagnosis/screens/diagnosis_screen.dart';
import 'package:closetta/features/diagnosis/screens/diagnosis_result_screen.dart';
import 'package:closetta/features/home/screens/home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_auth_repository.dart';

/// Phase UI-7D 補正3：診断3種・金額分析を v1 で一般ユーザー非表示にする。
/// UI 入口・BottomNav・ルート（直打ち/Deep Link/復元 state）を閉じる。
/// 内部 Service / Model / DB は温存する。
void main() {
  Future<ProviderContainer> boot(WidgetTester tester,
      {String initialLocation = RouteNames.home}) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final container = ProviderContainer(overrides: [
      authRepositoryProvider
          .overrideWithValue(FakeAuthRepository(loggedIn: true)),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
          container: container, child: const ClosettaApp()),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    return container;
  }

  group('Feature Flag', () {
    test('v1 通常設定で診断フラグは false', () {
      expect(FeatureFlags.diagnosis, isFalse);
    });
  });

  group('UI 入口', () {
    testWidgets('BottomNavigation に診断タブを表示しない', (tester) async {
      await boot(tester);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.text('ホーム'), findsOneWidget);
      expect(find.text('クローゼット'), findsOneWidget);
      // UI-1 §6：タブは4項目（設定はホームのヘッダーから開く）
      expect(find.text('提案'), findsOneWidget);
      expect(find.text('記録'), findsOneWidget);
      // 診断タブは非表示
      expect(find.text('診断'), findsNothing);
    });
  });

  group('Route Guard', () {
    testWidgets('診断トップへの直接遷移は Home へ戻す', (tester) async {
      final container = await boot(tester);
      container.read(routerProvider).go(RouteNames.diagnosis);
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      expect(find.byType(DiagnosisScreen), findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('金額分析（診断結果）への直接遷移も Home へ戻す', (tester) async {
      final container = await boot(tester);
      container.read(routerProvider).go(RouteNames.diagnosisResult, extra: 1);
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      expect(find.byType(DiagnosisResultScreen), findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('push（Deep Link相当）でも診断は開けない', (tester) async {
      final container = await boot(tester);
      container.read(routerProvider).push(RouteNames.diagnosis);
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      expect(find.byType(DiagnosisScreen), findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('内部実装の温存', () {
    testWidgets('診断画面ウィジェット自体はビルド可能（将来の再表示用）', (tester) async {
      // ルートは閉じるが Widget/Service は削除しない。
      await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(home: DiagnosisScreen()),
      ));
      await tester.pumpAndSettle();
      expect(find.byType(DiagnosisScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
