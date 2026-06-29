import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/features/settings/screens/settings_screen.dart';
import 'package:closetta/shared/widgets/location_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase: Settings から地域変更。データ層は mock。
Widget _app() => const ProviderScope(
      child: MaterialApp(home: SettingsScreen()),
    );

/// 使用状況カード追加で ListView が長くなったため、対象タイルまでスクロール。
Future<void> _scrollToRegionTile(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    find.text('地域設定'),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(find.text('地域設定'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    MockData.instance.user = MockData.instance.user
        .copyWith(prefecture: '埼玉県', city: '草加市');
  });

  testWidgets('Settings に現在の地域が表示される', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await _scrollToRegionTile(tester);
    expect(find.text('地域設定'), findsOneWidget);
    expect(find.text('埼玉県 草加市'), findsOneWidget);
  });

  testWidgets('地域設定タップで「準備中」ではなく選択UIが開く（現在値が初期表示）',
      (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await _scrollToRegionTile(tester);
    await tester.tap(find.text('地域設定'));
    await tester.pumpAndSettle();

    // 準備中 SnackBar は出ない（地域設定の placeholder メッセージ）
    expect(find.text('地域設定の変更 は準備中です'), findsNothing);
    // 地域変更シート（LocationPicker）が開く
    expect(find.byType(LocationPicker), findsOneWidget);
    expect(find.text('地域を変更'), findsOneWidget);
    expect(find.text('保存する'), findsOneWidget);
    // 現在値が初期表示
    expect(find.text('埼玉県'), findsOneWidget);
    expect(find.text('草加市'), findsOneWidget);
  });

  testWidgets('保存で Settings 表示が更新され「地域を更新しました」', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await _scrollToRegionTile(tester);
    await tester.tap(find.text('地域設定'));
    await tester.pumpAndSettle();

    // 都道府県を東京都へ変更（市区町村はリセットされる）
    await tester.tap(find.byKey(const Key('prefecture_field')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '東京');
    await tester.pumpAndSettle();
    await tester.tap(find.text('東京都'));
    await tester.pumpAndSettle();

    // 保存ボタンは市区町村未選択で無効
    final saveBtn = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, '保存する'));
    expect(saveBtn.onPressed, isNull);

    // 市区町村を選ぶ
    await tester.tap(find.byKey(const Key('city_field')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '渋谷');
    await tester.pumpAndSettle();
    await tester.tap(find.text('渋谷区'));
    await tester.pumpAndSettle();

    // 保存
    await tester.tap(find.widgetWithText(ElevatedButton, '保存する'));
    await tester.pumpAndSettle();

    expect(find.text('地域を更新しました'), findsOneWidget);
    expect(find.text('東京都 渋谷区'), findsOneWidget);
  });
}
