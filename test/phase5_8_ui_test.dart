import 'package:closetta/app.dart';
import 'package:closetta/core/providers.dart';
import 'package:closetta/features/closet/screens/closet_screen.dart';
import 'package:closetta/features/home/screens/home_screen.dart';
import 'package:closetta/features/home/widgets/ai_credit_chip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_auth_repository.dart';

/// Phase 5.8：UI軽微修正の確認。
/// - 下部タブは「クローゼット」（収納/持ち服/Closet は使わない）
/// - クローゼットタブから ClosetScreen へ遷移できる
/// - Home の AIクレジット表示は1か所（本文の重複カードは削除）
Future<void> _pumpHome(WidgetTester tester, ProviderContainer container) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const ClosettaApp()),
  );
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('下部タブのラベルは「クローゼット」（収納/持ち服/Closet を使わない）', (tester) async {
    final container = ProviderContainer(overrides: [
      authRepositoryProvider
          .overrideWithValue(FakeAuthRepository(loggedIn: true)),
    ]);
    addTearDown(container.dispose);
    await _pumpHome(tester, container);

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('クローゼット'), findsOneWidget); // 下部タブのラベル
    expect(find.text('収納'), findsNothing);
    expect(find.text('持ち服'), findsNothing);
    expect(find.text('Closet'), findsNothing);
  });

  testWidgets('クローゼットタブをタップすると ClosetScreen へ遷移する', (tester) async {
    final container = ProviderContainer(overrides: [
      authRepositoryProvider
          .overrideWithValue(FakeAuthRepository(loggedIn: true)),
    ]);
    addTearDown(container.dispose);
    await _pumpHome(tester, container);

    await tester.tap(find.text('クローゼット'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    expect(find.byType(ClosetScreen), findsOneWidget);
  });

  testWidgets('Home の AIクレジット表示は本文に重複カードを持たない', (tester) async {
    final container = ProviderContainer(overrides: [
      authRepositoryProvider
          .overrideWithValue(FakeAuthRepository(loggedIn: true)),
    ]);
    addTearDown(container.dispose);
    await _pumpHome(tester, container);

    // 右上のクレジット表示は残す（UI-1 で AppBar は廃止・ヘッダー内に配置）
    expect(find.byType(AppBar), findsNothing);
    expect(find.byType(AiCreditChip), findsOneWidget);
    // 本文の重複クレジットカードは削除済み（widget自体も撤去済み）
    expect(find.text('AIクレジット残高'), findsNothing);
  });
}
