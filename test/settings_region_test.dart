import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/features/settings/screens/profile_settings_screen.dart';
import 'package:closetta/features/settings/screens/settings_screen.dart';
import 'package:closetta/shared/widgets/location_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// 地域変更（Phase UI-7 §6.3 で設定トップ → プロフィール画面へ移動）。
/// データ層は mock。
Widget _profile() => const ProviderScope(
      child: MaterialApp(home: ProfileSettingsScreen()),
    );

Widget _settings() => const ProviderScope(
      child: MaterialApp(home: SettingsScreen()),
    );

Future<void> _scrollTo(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(target, 200,
      scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    MockData.instance.user =
        MockData.instance.user.copyWith(prefecture: '埼玉県', city: '草加市');
  });

  testWidgets('設定トップには現在の地域が表示され、タップでプロフィールへ遷移する導線がある', (tester) async {
    await tester.pumpWidget(_settings());
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.byKey(SettingsScreenKeys.regionEntry));
    expect(find.text('地域設定'), findsOneWidget);
    expect(find.text('埼玉県 草加市'), findsOneWidget);
  });

  testWidgets('プロフィール画面に現在の地域が表示される', (tester) async {
    await tester.pumpWidget(_profile());
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.byKey(ProfileSettingsKeys.regionTile));
    expect(find.text('地域設定'), findsOneWidget);
    expect(find.text('埼玉県 草加市'), findsOneWidget);
  });

  testWidgets('地域設定タップで選択UIが開く（現在値が初期表示）', (tester) async {
    await tester.pumpWidget(_profile());
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.byKey(ProfileSettingsKeys.regionTile));
    await tester.tap(find.byKey(ProfileSettingsKeys.regionTile));
    await tester.pumpAndSettle();

    // 地域変更シート（LocationPicker）が開く
    expect(find.byType(LocationPicker), findsOneWidget);
    expect(find.text('地域を変更'), findsOneWidget);
    expect(find.text('保存する'), findsWidgets);
    // 現在値が初期表示
    expect(find.text('埼玉県'), findsOneWidget);
    expect(find.text('草加市'), findsOneWidget);
  });

  testWidgets('保存でプロフィール表示が更新され「地域を更新しました」', (tester) async {
    await tester.pumpWidget(_profile());
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.byKey(ProfileSettingsKeys.regionTile));
    await tester.tap(find.byKey(ProfileSettingsKeys.regionTile));
    await tester.pumpAndSettle();

    // 都道府県を東京都へ変更（市区町村はリセットされる）
    await tester.tap(find.byKey(const Key('prefecture_field')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '東京');
    await tester.pumpAndSettle();
    await tester.tap(find.text('東京都'));
    await tester.pumpAndSettle();

    // 保存ボタンは市区町村未選択で無効
    final saveBtn = tester
        .widget<FilledButton>(find.widgetWithText(FilledButton, '保存する').last);
    expect(saveBtn.onPressed, isNull);

    // 市区町村を選ぶ
    await tester.tap(find.byKey(const Key('city_field')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '渋谷');
    await tester.pumpAndSettle();
    await tester.tap(find.text('渋谷区'));
    await tester.pumpAndSettle();

    // 保存
    await tester.tap(find.widgetWithText(FilledButton, '保存する').last);
    await tester.pumpAndSettle();

    expect(find.text('地域を更新しました'), findsOneWidget);
    expect(find.text('東京都 渋谷区'), findsOneWidget);
  });
}
