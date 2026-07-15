import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/models/share_card_payload.dart';
import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/features/share_card/share_card_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase UI-7E：共有シートのスキン追従（Rose）とキャンセル・生成中状態。
/// 出力仕様・ShareCardPayload・個人情報除外は変更しない。
void main() {
  tearDown(() {
    MockData.instance.user =
        MockData.instance.user.copyWith(designTheme: 'standard');
  });

  void useRose() {
    MockData.instance.user =
        MockData.instance.user.copyWith(designTheme: 'closettaRose');
  }

  const item = WardrobeItem(
    id: 'm1',
    userId: 'mock-user',
    itemName: '白ブラウス',
    mainCategory: 'トップス',
  );

  Future<void> openSheet(WidgetTester tester,
      {Size size = const Size(390, 2400), double textScale = 1.0}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: Consumer(builder: (context, ref, __) {
            return Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showShareCardSheet(
                      context, ref, ShareCardPayload.fromItem(item)),
                  child: const Text('OPEN'),
                ),
              ),
            );
          }),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OPEN'));
    await tester.pumpAndSettle();
  }

  testWidgets('Rose：タイトル・説明・共有/キャンセルを表示', (tester) async {
    useRose();
    await openSheet(tester);
    expect(find.text('共有カードを作成'), findsOneWidget);
    expect(find.text('デザインを選んでSNSなどに共有できます'), findsOneWidget);
    expect(find.text('共有する'), findsOneWidget);
    expect(find.text('キャンセル'), findsOneWidget);
  });

  testWidgets('キャンセルでシートを閉じる（エラー扱いしない）', (tester) async {
    useRose();
    await openSheet(tester);
    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();
    expect(find.text('共有カードを作成'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('standard でもタイトル・共有CTAを表示（回帰）', (tester) async {
    await openSheet(tester);
    expect(find.text('共有カードを作成'), findsOneWidget);
    expect(find.text('共有する'), findsOneWidget);
  });

  testWidgets('320px・textScale1.3 で overflow しない', (tester) async {
    useRose();
    await openSheet(tester, size: const Size(320, 2600), textScale: 1.3);
    expect(tester.takeException(), isNull);
  });
}
