import 'package:closetta/core/providers.dart';
import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/features/closet/screens/item_detail_screen.dart';
import 'package:closetta/features/closet/widgets/wardrobe_item_card.dart';
import 'package:closetta/features/diagnosis/screens/diagnosis_result_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase UI-7D 補正2：着用単価（1回コスト / cost-per-wear）を
/// 一般ユーザーが到達可能な全スキン・全画面で非表示にする。
/// 購入金額・着用回数・最終着用日は維持する。内部計算は変更しない。
void main() {
  tearDown(() {
    MockData.instance.user =
        MockData.instance.user.copyWith(designTheme: 'standard');
  });

  // 12000円 / 4回 = 300円/回 の着用単価が計算可能なアイテム
  const priced = WardrobeItem(
    id: 'cpw-1',
    userId: 'mock-user',
    itemName: 'コスパ確認コート',
    mainCategory: 'アウター',
    purchasePrice: 12000,
    wearCount: 4,
    lastWornDate: null,
  );

  Future<void> pumpDetail(WidgetTester tester, String skin) async {
    MockData.instance.user =
        MockData.instance.user.copyWith(designTheme: skin);
    tester.view.physicalSize = const Size(390, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        itemDetailProvider('cpw-1').overrideWith((ref) async => priced),
      ],
      child: const MaterialApp(home: ItemDetailScreen(itemId: 'cpw-1')),
    ));
    await tester.pumpAndSettle();
  }

  group('アイテム詳細（全スキンで着用単価非表示）', () {
    for (final skin in ['standard', 'atelier', 'notebook', 'closettaRose']) {
      testWidgets('$skin：1回コスト・◯円/回を出さず、着用回数は表示', (tester) async {
        await pumpDetail(tester, skin);
        expect(find.text('1回コスト'), findsNothing);
        expect(find.text('着用単価'), findsNothing);
        expect(find.textContaining('/ 回'), findsNothing);
        expect(find.textContaining('300'), findsNothing); // 12000/4=300 を出さない
        // 着用回数は維持
        expect(find.text('着用回数'), findsOneWidget);
        expect(find.text('4回'), findsOneWidget);
      });
    }
  });

  group('クローゼットカード（着用単価非表示・着用回数維持）', () {
    testWidgets('着用回数のみ表示し、単価ラベルは出さない', (tester) async {
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 180,
              height: 240,
              child: WardrobeItemCard(item: priced, onTap: () {}),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('着用4回'), findsOneWidget);
      expect(find.textContaining('/ 回'), findsNothing);
      expect(find.textContaining('300'), findsNothing);
    });
  });

  group('診断 金額分析（着用単価非表示・金額情報は維持）', () {
    testWidgets('コスパ表記・◯円/回を出さず、総額は表示', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          allItemsProvider.overrideWith((ref) async => const [priced]),
        ],
        child: const MaterialApp(
          home: DiagnosisResultScreen(initialTab: 1),
        ),
      ));
      await tester.pumpAndSettle();
      // タブ・見出しから「コスパ」表記を排除
      expect(find.text('コスパ'), findsNothing);
      expect(find.text('金額・コスパ分析'), findsNothing);
      expect(find.text('コスパが良い'), findsNothing);
      expect(find.textContaining('/ 回'), findsNothing);
      // 金額情報（総額）は維持
      expect(find.text('金額分析'), findsOneWidget);
      expect(find.text('クローゼット総額'), findsOneWidget);
    });
  });
}
