import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/features/settings/screens/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.24：Settings のデザイン選択。
Widget _app() => const ProviderScope(
      child: MaterialApp(home: SettingsScreen()),
    );

Future<void> _scrollTo(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(
    target,
    150,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() {
    MockData.instance.user =
        MockData.instance.user.copyWith(designTheme: 'standard');
  });

  testWidgets('デザイン項目と現在のテーマ名が表示される', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.text('デザイン'));
    expect(find.text('デザイン'), findsOneWidget);
    expect(find.text('現在：スタンダード'), findsOneWidget);
  });

  testWidgets('タップで選択シートが開き、3種類が表示される', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.text('デザイン'));
    await tester.tap(find.text('デザイン'));
    await tester.pumpAndSettle();

    expect(find.text('デザインを選択'), findsOneWidget);
    expect(find.text('スタンダード'), findsOneWidget);
    expect(find.text('コンパクト'), findsOneWidget);
    expect(find.text('ふんわり'), findsOneWidget);
  });

  testWidgets('コンパクトを選ぶと保存され、表示が更新される', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.text('デザイン'));
    await tester.tap(find.text('デザイン'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('コンパクト'));
    await tester.pumpAndSettle();

    expect(find.text('デザインを変更しました'), findsOneWidget);
    expect(MockData.instance.user.designTheme, 'compact');
    await _scrollTo(tester, find.text('デザイン'));
    expect(find.text('現在：コンパクト'), findsOneWidget);
  });
}
