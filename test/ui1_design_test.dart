import 'dart:io';

import 'package:closetta/app.dart';
import 'package:closetta/core/providers.dart';
import 'package:closetta/core/router/route_names.dart';
import 'package:closetta/core/theme/app_theme.dart';
import 'package:closetta/core/theme/closetta_brand.dart';
import 'package:closetta/core/theme/color_tokens.dart';
import 'package:closetta/core/theme/design_tokens.dart';
import 'package:closetta/data/models/user_profile.dart';
import 'package:closetta/features/closet/screens/closet_screen.dart';
import 'package:closetta/features/home/screens/home_screen.dart';
import 'package:closetta/features/outfits/screens/outfits_screen.dart';
import 'package:closetta/features/settings/screens/settings_screen.dart';
import 'package:closetta/features/wear_log/screens/wear_log_history_screen.dart';
import 'package:closetta/shared/widgets/app_bottom_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_auth_repository.dart';

/// Phase UI-1 §11：固定デザイン・下部ナビ・オーバーフローの回帰テスト。
Future<ProviderContainer> _boot(WidgetTester tester,
    {List<Override> overrides = const []}) async {
  final container = ProviderContainer(overrides: [
    authRepositoryProvider
        .overrideWithValue(FakeAuthRepository(loggedIn: true)),
    ...overrides,
  ]);
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const ClosettaApp()),
  );
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pumpAndSettle(const Duration(milliseconds: 200));
  return container;
}

/// 下部ナビの項目（同名テキストが本文にもあるためナビ内に限定する）。
Finder _navItem(String label) => find.descendant(
      of: find.byType(BottomNavigationBar),
      matching: find.text(label),
    );

void main() {
  group('固定テーマ（§3）', () {
    test('トークンは1種類のみ（切替用の別テーマを持たない）', () {
      expect(ColorTokens.brand.primary, ClosettaBrand.primary);
      expect(ColorTokens.brand.background, ClosettaBrand.background);
      expect(DesignTokens.brand.buttonRadius, 999);
      expect(DesignTokens.brand.cardRadius, inInclusiveRange(20, 24));
      expect(DesignTokens.chipRadius, inInclusiveRange(14, 18));
      expect(DesignTokens.smallRadius, inInclusiveRange(10, 12));
      expect(DesignTokens.modalRadius, inInclusiveRange(24, 28));
    });

    test('ThemeData は固定ライトテーマ（ボタンはピル）', () {
      final t = AppTheme.light;
      expect(t.brightness, Brightness.light);
      expect(t.scaffoldBackgroundColor, ClosettaBrand.background);
      expect(t.appBarTheme.elevation, 0);
      final shape =
          t.filledButtonTheme.style?.shape?.resolve(const <WidgetState>{});
      expect(shape, isA<StadiumBorder>());
    });
  });

  group('切替機構の削除（§4）', () {
    test('テーマ・アクセントカラーの切替ソースが存在しない', () {
      for (final path in const [
        'lib/core/theme/app_design_theme.dart',
        'lib/core/theme/app_theme_color.dart',
        'lib/core/theme/design_theme_cache.dart',
        'lib/core/theme/theme_color_cache.dart',
        'lib/features/settings/widgets/design_skin_sheet.dart',
        'lib/features/settings/widgets/theme_color_sheet.dart',
      ]) {
        expect(File(path).existsSync(), isFalse, reason: '$path は削除済みのはず');
      }
    });

    test('lib 配下にスキン分岐・テーマ切替の識別子が残っていない', () {
      final offenders = <String>[];
      for (final f in Directory('lib').listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        final src = f.readAsStringSync();
        for (final needle in const [
          'designThemeProvider',
          'themeColorProvider',
          'AppDesignTheme',
          'AppThemeColor',
          'closettaRose',
          'updateDesignTheme',
          'updateThemeColor',
        ]) {
          if (src.contains(needle)) offenders.add('${f.path}: $needle');
        }
      }
      expect(offenders, isEmpty);
    });

    testWidgets('設定画面にテーマカラー・デザインの切替導線が無い', (tester) async {
      await _boot(tester);
      await tester.tap(find.byTooltip('設定'));
      await tester.pumpAndSettle();

      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.text('テーマカラー'), findsNothing);
      expect(find.text('デザイン'), findsNothing);
      expect(find.text('ダークモード'), findsNothing);
    });
  });

  group('下部ナビゲーション（§6）', () {
    test('タブは4項目に固定される', () {
      expect(AppBottomNavigation.tabs.length, 4);
      expect(
        AppBottomNavigation.tabs.map((t) => t.label).toList(),
        ['ホーム', 'クローゼット', '提案', '記録'],
      );
      expect(
        AppBottomNavigation.tabs.map((t) => t.path).toList(),
        [
          RouteNames.home,
          RouteNames.closet,
          RouteNames.outfits,
          RouteNames.records,
        ],
      );
    });

    testWidgets('4タブがすべて表示され、タップで画面が切り替わる', (tester) async {
      await _boot(tester);

      expect(find.byType(HomeScreen), findsOneWidget);
      for (final label in const ['ホーム', 'クローゼット', '提案', '記録']) {
        expect(find.text(label), findsWidgets, reason: '$label タブが無い');
      }
      // 診断・設定はタブに出さない
      expect(_navItem('診断'), findsNothing);
      expect(_navItem('設定'), findsNothing);

      await tester.tap(_navItem('クローゼット'));
      await tester.pumpAndSettle();
      expect(find.byType(ClosetScreen), findsOneWidget);

      await tester.tap(_navItem('提案'));
      await tester.pumpAndSettle();
      expect(find.byType(OutfitScreen), findsOneWidget);

      await tester.tap(_navItem('記録'));
      await tester.pumpAndSettle();
      expect(find.byType(WearLogHistoryScreen), findsOneWidget);

      await tester.tap(_navItem('ホーム'));
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets('ラベルは選択・未選択いずれも常に表示される', (tester) async {
      await _boot(tester);
      final bar =
          tester.widget<BottomNavigationBar>(find.byType(BottomNavigationBar));
      expect(bar.showSelectedLabels, isTrue);
      expect(bar.showUnselectedLabels, isTrue);
      expect(bar.type, BottomNavigationBarType.fixed);
      expect(bar.selectedItemColor, ClosettaBrand.primary);
      expect(bar.unselectedItemColor, ClosettaBrand.textSecondary);
    });
  });

  group('レイアウト（§9）', () {
    testWidgets('長い表示名・小さい画面でもオーバーフローしない', (tester) async {
      tester.view.physicalSize = const Size(320 * 3, 568 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await _boot(tester, overrides: [
        currentProfileProvider.overrideWith((ref) async => const UserProfile(
              id: 'u1',
              displayName: 'とてもとてもとてもとても長い表示名のユーザーさんこんにちは',
              onboardingCompleted: true,
              plan: 'free',
            )),
      ]);

      expect(tester.takeException(), isNull);
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets('フォント拡大（1.5倍）でもホーム・下部ナビが破綻しない', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await _boot(tester);

      expect(tester.takeException(), isNull);
      expect(find.byType(HomeScreen), findsOneWidget);
      // ラベルが折り返さないよう倍率を抑えている（クローゼットは1行）
      expect(_navItem('クローゼット'), findsOneWidget);
    });
  });
}
