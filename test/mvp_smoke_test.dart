import 'package:closetta/core/providers.dart';
import 'package:closetta/data/models/user_profile.dart';
import 'package:closetta/features/closet/screens/closet_screen.dart';
import 'package:closetta/features/diagnosis/screens/diagnosis_screen.dart';
import 'package:closetta/features/home/screens/home_screen.dart';
import 'package:closetta/features/purchase_memo/screens/purchase_memo_screen.dart';
import 'package:closetta/features/settings/screens/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.25：MVP スモークテスト。主要5画面がクラッシュせず表示される。
Future<void> _pump(WidgetTester tester, Widget screen,
    {List<Override> overrides = const []}) async {
  await tester.pumpWidget(ProviderScope(
    overrides: overrides,
    child: MaterialApp(home: screen),
  ));
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

void main() {
  testWidgets('Home が表示される', (tester) async {
    await _pump(tester, const HomeScreen());
    expect(find.byType(HomeScreen), findsOneWidget);
    // UI-1：AppBar を廃止し、ヘッダーは日付＋あいさつになった
    expect(find.text('今日のコーデ'), findsOneWidget);
  });

  testWidgets('Closet が表示される', (tester) async {
    await _pump(tester, const ClosetScreen());
    expect(find.byType(ClosetScreen), findsOneWidget);
  });

  testWidgets('PurchaseMemo が表示される', (tester) async {
    await _pump(tester, const PurchaseMemoScreen());
    expect(find.byType(PurchaseMemoScreen), findsOneWidget);
    expect(find.text('購入予定メモ'), findsOneWidget);
  });

  testWidgets('Diagnosis が表示される', (tester) async {
    await _pump(tester, const DiagnosisScreen());
    expect(find.byType(DiagnosisScreen), findsOneWidget);
    expect(find.text('診断'), findsOneWidget);
  });

  testWidgets('Settings が表示される', (tester) async {
    await _pump(tester, const SettingsScreen());
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.text('設定'), findsOneWidget);
  });

  testWidgets('テーマカラー変更後（mint）でも Home が表示される', (tester) async {
    await _pump(tester, const HomeScreen(), overrides: [
      currentProfileProvider.overrideWith(
          (ref) async => const UserProfile(id: 'u', themeColor: 'mint')),
    ]);
    expect(find.byType(HomeScreen), findsOneWidget);
  });
}
