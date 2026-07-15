import 'dart:async';

import 'package:closetta/app.dart';
import 'package:closetta/core/providers.dart';
import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/models/credit_balance.dart';
import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/features/ai_outfit/screens/ai_outfit_screen.dart';
import 'package:closetta/features/home/screens/home_screen.dart';
import 'package:closetta/features/home/screens/rose_home_view.dart';
import 'package:closetta/features/home/widgets/ai_credit_chip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_auth_repository.dart';

/// Phase UI-2：CLOSETTA Rose 専用ホーム。
void main() {
  tearDown(() {
    MockData.instance.user = MockData.instance.user
        .copyWith(designTheme: 'standard', plan: 'free');
  });

  void useRose() {
    MockData.instance.user =
        MockData.instance.user.copyWith(designTheme: 'closettaRose');
  }

  Widget app() => const ProviderScope(child: MaterialApp(home: HomeScreen()));

  group('roseGreeting（時間帯別挨拶）', () {
    test('05:00–10:59 はおはよう / 11:00–17:59 はこんにちは / 夜はこんばんは', () {
      final d = DateTime(2026, 7, 13);
      expect(roseGreeting(d.copyWith(hour: 5), 'ベル'), 'おはよう、ベルさん');
      expect(roseGreeting(d.copyWith(hour: 10), 'ベル'), 'おはよう、ベルさん');
      expect(roseGreeting(d.copyWith(hour: 11), 'ベル'), 'こんにちは、ベルさん');
      expect(roseGreeting(d.copyWith(hour: 17), 'ベル'), 'こんにちは、ベルさん');
      expect(roseGreeting(d.copyWith(hour: 18), 'ベル'), 'こんばんは、ベルさん');
      expect(roseGreeting(d.copyWith(hour: 4), 'ベル'), 'こんばんは、ベルさん');
    });

    test('displayName が空なら敬体フォールバック', () {
      final d = DateTime(2026, 7, 13);
      expect(roseGreeting(d.copyWith(hour: 8), null), 'おはようございます');
      expect(roseGreeting(d.copyWith(hour: 8), '  '), 'おはようございます');
      expect(roseGreeting(d.copyWith(hour: 12), ''), 'こんにちは');
      expect(roseGreeting(d.copyWith(hour: 22), ''), 'こんばんは');
    });
  });

  group('isLongUnworn（30日以上判定）', () {
    final now = DateTime(2026, 7, 13);
    WardrobeItem item({DateTime? last}) => WardrobeItem(
        id: 'x', userId: 'u', mainCategory: 'トップス', lastWornDate: last);
    test('未着用（null）は該当する', () {
      expect(isLongUnworn(item(), now), true);
    });
    test('30日以上前は該当・30日未満は非該当', () {
      expect(isLongUnworn(item(last: now.subtract(const Duration(days: 31))), now),
          true);
      expect(isLongUnworn(item(last: now.subtract(const Duration(days: 5))), now),
          false);
    });
  });

  group('スキン分岐', () {
    testWidgets('closettaRose なら RoseHomeView を表示する', (tester) async {
      useRose();
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(find.byType(RoseHomeView), findsOneWidget);
    });

    testWidgets('既存スキン（standard）では従来ホームのまま', (tester) async {
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(find.byType(RoseHomeView), findsNothing);
      // 従来ホームの要素（クイックアクション）が出る
      expect(find.text('クイックアクション'), findsOneWidget);
    });
  });

  group('Rose ホームの表示', () {
    testWidgets('サマリー3項目・CTA・天気・着用/メモ/Premium/広告（Free）', (tester) async {
      tester.view.physicalSize = const Size(390, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      useRose();
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();

      // サマリー3項目
      expect(find.text('登録アイテム'), findsOneWidget);
      expect(find.text('AI残り'), findsOneWidget);
      expect(find.text('30日以上'), findsOneWidget);
      expect(find.text('${MockData.instance.items.length}'), findsWidgets);
      // AIコーデCTA（タップではクレジット消費しない・遷移のみ）
      expect(find.text('今日のコーデをAIで提案'), findsOneWidget);
      expect(find.text('提案をみる'), findsOneWidget);
      // 天気（mock は成功データ）
      expect(find.textContaining('℃'), findsWidgets);
      // 最近の着用（mock は lastWornDate なし → 空状態でもクラッシュしない）
      expect(find.text('最近の着用'), findsOneWidget);
      // 購入メモ概要（Free 上限 20）
      expect(find.textContaining('購入メモ'), findsWidgets);
      expect(find.textContaining('/ 20件'), findsOneWidget);
      // Premium 導線と広告枠（Free）
      expect(find.text('CLOSETTA Premium'), findsOneWidget);
      expect(find.text('広告スペース'), findsOneWidget);
      // 右上のAIクレジットチップは Rose では非表示（UI-2 補正）。
      // AI残数はサマリーカードにのみ表示する。
      expect(find.byType(AiCreditChip), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Premium では Premium導線と広告枠を出さない', (tester) async {
      tester.view.physicalSize = const Size(390, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      MockData.instance.user = MockData.instance.user
          .copyWith(designTheme: 'closettaRose', plan: 'premium');
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();

      expect(find.text('CLOSETTA Premium'), findsNothing);
      expect(find.text('広告スペース'), findsNothing);
      // Premium の購入メモ上限は 200
      expect(find.textContaining('/ 200件'), findsOneWidget);
    });

    testWidgets('AIクレジット loading 中は -- を表示し例外を出さない', (tester) async {
      useRose();
      final never = Completer<CreditBalance>(); // 解決しない＝loading 継続
      await tester.pumpWidget(ProviderScope(
        overrides: [
          creditBalanceProvider.overrideWith((ref) => never.future),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('--'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('320px 幅・textScale 1.3 でも overflow しない', (tester) async {
      tester.view.physicalSize = const Size(320, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      useRose();
      await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(1.3)),
            child: HomeScreen(),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('AIコーデCTA の遷移', () {
    testWidgets('タップで既存AIコーデ画面へ・二重タップでも1画面のみ', (tester) async {
      tester.view.physicalSize = const Size(390, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      useRose();
      final container = ProviderContainer(overrides: [
        authRepositoryProvider
            .overrideWithValue(FakeAuthRepository(loggedIn: true)),
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
          container: container, child: const ClosettaApp()));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));

      expect(find.byType(RoseHomeView), findsOneWidget);
      await tester.tap(find.text('提案をみる'));
      await tester.tap(find.text('提案をみる'), warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(find.byType(AiOutfitScreen), findsOneWidget);
    });
  });
}
