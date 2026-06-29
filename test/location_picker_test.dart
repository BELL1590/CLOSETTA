import 'package:closetta/shared/widgets/location_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.14：LocationPicker（都道府県→市区町村の選択式）。
/// 親（Onboarding）の挙動を模した host で disabled/enabled/reset を検証。
class _Host extends StatefulWidget {
  const _Host();
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  String? prefecture;
  String? city;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: LocationPicker(
          prefecture: prefecture,
          city: city,
          onPrefectureChanged: (p) => setState(() {
            prefecture = p;
            city = null; // 都道府県変更でリセット
          }),
          onCityChanged: (c) => setState(() => city = c),
        ),
      ),
    );
  }
}

/// 選択シートを開き、検索で絞り込んでから項目を選ぶ。
Future<void> _pick(
    WidgetTester tester, Key field, String query, String value) async {
  await tester.tap(find.byKey(field));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField), query);
  await tester.pumpAndSettle();
  await tester.tap(find.text(value));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('都道府県未選択時は市区町村が「都道府県を選択してください」', (tester) async {
    await tester.pumpWidget(const _Host());
    expect(find.text('都道府県を選択してください'), findsOneWidget);
  });

  testWidgets('都道府県→市区町村の選択ができ、変更で市区町村がリセットされる',
      (tester) async {
    await tester.pumpWidget(const _Host());

    await _pick(tester, const Key('prefecture_field'), '埼玉', '埼玉県');
    expect(find.text('埼玉県'), findsOneWidget);
    // 市区町村が選択可能（プレースホルダが変わる）
    expect(find.text('選択してください'), findsOneWidget);

    await _pick(tester, const Key('city_field'), '草加', '草加市');
    expect(find.text('草加市'), findsOneWidget);

    // 都道府県を変更 → 市区町村リセット
    await _pick(tester, const Key('prefecture_field'), '東京', '東京都');
    expect(find.text('草加市'), findsNothing);
    expect(find.text('選択してください'), findsOneWidget);
  });

  testWidgets('市区町村シートで検索できる', (tester) async {
    await tester.pumpWidget(const _Host());
    await _pick(tester, const Key('prefecture_field'), '東京', '東京都');

    await tester.tap(find.byKey(const Key('city_field')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '渋谷');
    await tester.pumpAndSettle();

    expect(find.text('渋谷区'), findsOneWidget);
    expect(find.text('港区'), findsNothing);
  });
}
