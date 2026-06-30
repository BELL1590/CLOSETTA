import 'package:closetta/core/providers.dart';
import 'package:closetta/core/theme/color_tokens.dart';
import 'package:closetta/data/models/user_profile.dart';
import 'package:closetta/features/closet/screens/closet_screen.dart';
import 'package:closetta/features/diagnosis/screens/diagnosis_screen.dart';
import 'package:closetta/features/home/screens/home_screen.dart';
import 'package:closetta/features/purchase_memo/screens/purchase_memo_screen.dart';
import 'package:closetta/features/settings/screens/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.24.2：主要画面の Scaffold 背景が colorTokens.background に追従する。
Future<void> _expectBackground(WidgetTester tester, Widget screen) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      currentProfileProvider
          .overrideWith((ref) async => const UserProfile(id: 'u', themeColor: 'mint')),
    ],
    child: MaterialApp(home: screen),
  ));
  await tester.pumpAndSettle();

  final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
  expect(scaffold.backgroundColor, ColorTokens.mint.background);
}

void main() {
  testWidgets('Home の背景がテーマカラーに追従', (tester) async {
    await _expectBackground(tester, const HomeScreen());
  });
  testWidgets('Closet の背景がテーマカラーに追従', (tester) async {
    await _expectBackground(tester, const ClosetScreen());
  });
  testWidgets('PurchaseMemo の背景がテーマカラーに追従', (tester) async {
    await _expectBackground(tester, const PurchaseMemoScreen());
  });
  testWidgets('Diagnosis の背景がテーマカラーに追従', (tester) async {
    await _expectBackground(tester, const DiagnosisScreen());
  });
  testWidgets('Settings の背景がテーマカラーに追従', (tester) async {
    await _expectBackground(tester, const SettingsScreen());
  });
}
