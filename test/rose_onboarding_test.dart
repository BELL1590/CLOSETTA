import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/features/onboarding/screens/onboarding_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase UI-7A：CLOSETTA Rose 専用オンボーディング。
/// ページ数（4）・完了フラグ・地域設定フローは standard と共有する。
void main() {
  setUp(() {
    MockData.instance.user = MockData.instance.user
        .copyWith(onboardingCompleted: false);
  });
  tearDown(() {
    MockData.instance.user = MockData.instance.user
        .copyWith(designTheme: 'standard', onboardingCompleted: true);
  });

  void useRose() {
    MockData.instance.user =
        MockData.instance.user.copyWith(designTheme: 'closettaRose');
  }

  Future<void> pump(WidgetTester tester,
      {Size size = const Size(390, 2400)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const ProviderScope(
      child: MaterialApp(home: OnboardingScreen()),
    ));
    await tester.pumpAndSettle();
  }

  /// 選択シートを開き、検索で絞り込んでから項目を選ぶ（LocationPicker共通）。
  Future<void> pick(
      WidgetTester tester, Key field, String query, String value) async {
    await tester.tap(find.byKey(field));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), query);
    await tester.pumpAndSettle();
    await tester.tap(find.text(value));
    await tester.pumpAndSettle();
  }

  group('スキン分岐', () {
    testWidgets('closettaRose なら Rose オンボーディング（ドット式）', (tester) async {
      useRose();
      await pump(tester);
      expect(find.text('はじめの設定'), findsOneWidget);
      expect(find.text('1/4'), findsOneWidget);
      expect(find.text('CLOSETTAで叶えたいことは？'), findsOneWidget);
      // 既存 AppBar 見出し（一体文字列）は出ない
      expect(find.text('はじめの設定 (1/4)'), findsNothing);
    });

    testWidgets('standard では既存オンボーディングのまま', (tester) async {
      await pump(tester);
      expect(find.text('はじめの設定 (1/4)'), findsOneWidget);
      expect(find.text('1/4'), findsNothing);
    });
  });

  group('ページ進行・完了', () {
    testWidgets('次へで進み、最終ページは地域未選択だと はじめる が無効',
        (tester) async {
      useRose();
      await pump(tester);

      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text('次へ'));
        await tester.pumpAndSettle();
      }
      expect(find.text('お住まいの地域は？'), findsOneWidget);
      expect(find.text('4/4'), findsOneWidget);

      final cta = tester.widget<ElevatedButton>(find.ancestor(
        of: find.text('はじめる'),
        matching: find.byType(ElevatedButton),
      ));
      expect(cta.onPressed, isNull);
    });

    testWidgets('地域選択 → はじめる で完了フラグが立つ（既存フロー共有）',
        (tester) async {
      useRose();
      await pump(tester);
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text('次へ'));
        await tester.pumpAndSettle();
      }
      await pick(tester, const Key('prefecture_field'), '埼玉', '埼玉県');
      await pick(tester, const Key('city_field'), '草加', '草加市');

      await tester.tap(find.text('はじめる'));
      await tester.pumpAndSettle();

      expect(MockData.instance.user.onboardingCompleted, isTrue);
      expect(MockData.instance.user.prefecture, '埼玉県');
    });
  });

  group('レスポンシブ', () {
    testWidgets('320px 幅で overflow しない', (tester) async {
      useRose();
      await pump(tester, size: const Size(320, 2400));
      expect(tester.takeException(), isNull);

      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text('次へ'));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    });
  });
}
