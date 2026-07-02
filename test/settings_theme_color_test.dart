import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/features/settings/screens/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.24.1 / 5.29：Settings のテーマカラー選択とデザイン（スキン）選択。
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
        MockData.instance.user.copyWith(themeColor: 'closetta_pink');
  });

  testWidgets('テーマカラー項目と現在のカラー名が表示される（デザイン項目もある）',
      (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.text('テーマカラー'));
    expect(find.text('テーマカラー'), findsOneWidget);
    expect(find.text('現在：CLOSETTAピンク'), findsOneWidget);
    // Phase 5.29：デザイン（スキン）選択タイル
    await _scrollTo(tester, find.text('デザイン'));
    expect(find.text('デザイン'), findsOneWidget);
    expect(find.text('現在：スタンダード'), findsOneWidget);
  });

  testWidgets('タップでカラー選択シートが開き、5色が表示される', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.text('テーマカラー'));
    await tester.tap(find.text('テーマカラー'));
    await tester.pumpAndSettle();

    expect(find.text('テーマカラーを選択'), findsOneWidget);
    expect(find.text('CLOSETTAピンク'), findsOneWidget);
    expect(find.text('ラテベージュ'), findsOneWidget);
    expect(find.text('モカブラウン'), findsOneWidget);
    expect(find.text('ミント'), findsOneWidget);
    expect(find.text('ラベンダー'), findsOneWidget);
    // コンパクト/ふんわり は出さない
    expect(find.text('コンパクト'), findsNothing);
    expect(find.text('ふんわり'), findsNothing);
  });

  testWidgets('ミントを選ぶと保存され、表示が更新される', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.text('テーマカラー'));
    await tester.tap(find.text('テーマカラー'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('ミント'));
    await tester.pumpAndSettle();

    expect(find.text('テーマカラーを変更しました'), findsOneWidget);
    expect(MockData.instance.user.themeColor, 'mint');
    await _scrollTo(tester, find.text('テーマカラー'));
    expect(find.text('現在：ミント'), findsOneWidget);
  });
}
